#include <node_api.h>
#include <git2.h>
#include <git2/diff.h>
#include <git2/graph.h>
#include <git2/merge.h>
#include <git2/reset.h>

#include <dirent.h>
#include <errno.h>
#include <limits.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define MAX_ARGUMENT_BYTES 8192
#define OPENHARMONY_SYSTEM_CA_FILE "/etc/ssl/certs/cacert.pem"
// 所有 native Git 网络操作共用 libgit2 的进程级超时设置。
#define GIT_NETWORK_CONNECT_TIMEOUT_MS 15000
#define GIT_NETWORK_IO_TIMEOUT_MS 30000

typedef enum {
  PROGRESS_PHASE_NONE = 0,
  PROGRESS_PHASE_FETCH,
  PROGRESS_PHASE_PUSH,
} progress_phase_t;

typedef struct {
  unsigned int total_objects;
  unsigned int indexed_objects;
  unsigned int received_objects;
  unsigned int local_objects;
  unsigned int total_deltas;
  unsigned int indexed_deltas;
  size_t received_bytes;
  progress_phase_t phase;
} progress_event_t;

typedef struct {
  napi_env env;
  napi_deferred deferred;
  napi_async_work async_work;
  char *url;
  char *target_path;
  char *branch;
  char *username;
  char *password;
  char *bearer_token;
  char *ca_file;
  napi_threadsafe_function progress_function;
  int result_code;
  char *error_message;
  unsigned int auth_callback_allowed_types;
  unsigned int auth_callback_calls;
  bool auth_callback_invoked;
  bool auth_username_present;
  bool auth_password_present;
  bool auth_bearer_present;
  bool cancel_aborted;
} clone_work_t;

typedef struct {
  napi_env env;
  napi_deferred deferred;
  napi_async_work async_work;
  char *operation;
  char *repository_path;
  char *remote_url;
  char *target_branch;
  char *username;
  char *password;
  char *bearer_token;
  char *ca_file;
  char *message;
  char *author_name;
  char *author_email;
  char *result_text;
  char *error_message;
  char *push_status;
  bool remote_branch_exists;
  progress_phase_t progress_phase;
  napi_threadsafe_function progress_function;
  int result_code;
  // 本任务排队时捕获的拉取取消代次；cancelPull 只推进全局代次，不碰工作线程锁。
  unsigned long long pull_cancel_generation;
} git_operation_work_t;

typedef enum {
  PROPERTY_READ_ERROR = -1,
  PROPERTY_MISSING = 0,
  PROPERTY_PRESENT = 1,
} property_status_t;

static pthread_mutex_t g_clone_mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_once_t g_init_once = PTHREAD_ONCE_INIT;
static int g_init_result = -1;

// 取消标志：JS 线程置位（cancelClone）、libgit2 工作线程检查（execute_clone /
// transfer_progress / credentials 回调）。跨线程访问，用原子内建操作，
// 不复用 g_clone_mutex——cancel 从 JS 线程调用时 clone 正持锁，加锁会死锁。
static int g_clone_cancel_flag = 0;

static const char *const CLONE_CANCELLED_DETAIL = "clone cancelled by user";
static const char *const PULL_CANCELLED_DETAIL = "pull cancelled by user";
static unsigned long long g_pull_cancel_generation = 0;

static void request_clone_cancel(void) {
  __atomic_store_n(&g_clone_cancel_flag, 1, __ATOMIC_SEQ_CST);
}

static void clear_clone_cancel(void) {
  __atomic_store_n(&g_clone_cancel_flag, 0, __ATOMIC_SEQ_CST);
}

static bool clone_cancel_requested(void) {
  return __atomic_load_n(&g_clone_cancel_flag, __ATOMIC_SEQ_CST) != 0;
}

// v2.70：取消代次而非布尔标志。每个拉取任务在排队时捕获代次；取消只推进全局代次，
// 因而尚未开始/回调中的旧拉取能观察到取消，而之后新建的拉取天然捕获新代次、不受残留请求影响。
// 与 clone 取消一样用原子内建，不能在 JS 线程争用 g_clone_mutex（工作线程持锁时取消会死锁）。
static unsigned long long current_pull_cancel_generation(void) {
  return __atomic_load_n(&g_pull_cancel_generation, __ATOMIC_SEQ_CST);
}

static void request_pull_cancel(void) {
  (void)__atomic_add_fetch(&g_pull_cancel_generation, 1, __ATOMIC_SEQ_CST);
}

static bool pull_cancel_requested(const git_operation_work_t *work) {
  if (work == NULL || work->operation == NULL ||
      strcmp(work->operation, "pull") != 0) {
    return false;
  }
  return current_pull_cancel_generation() != work->pull_cancel_generation;
}

static void mark_pull_cancelled(git_operation_work_t *work, int result_code) {
  char *detail = strdup(PULL_CANCELLED_DETAIL);
  if (detail != NULL) {
    free(work->error_message);
    work->error_message = detail;
  }
  work->result_code = result_code;
}

// 统一写入「已取消」错误详情；strdup 失败时保留 capture_clone_error 的原始
// 详情（error_message 为 NULL 时 complete_clone 回落 "unknown error"）。
static void mark_clone_cancelled(clone_work_t *work, int result_code) {
  char *detail = strdup(CLONE_CANCELLED_DETAIL);
  if (detail != NULL) {
    free(work->error_message);
    work->error_message = detail;
  }
  work->result_code = result_code;
}

static char *format_text(const char *format, ...) {
  va_list args;
  va_start(args, format);
  const int required = vsnprintf(NULL, 0, format, args);
  va_end(args);
  if (required < 0) {
    return NULL;
  }
  char *text = (char *)malloc((size_t)required + 1);
  if (text == NULL) {
    return NULL;
  }
  va_start(args, format);
  const int written = vsnprintf(text, (size_t)required + 1, format, args);
  va_end(args);
  if (written != required) {
    free(text);
    return NULL;
  }
  return text;
}

static bool url_has_embedded_credentials(const char *url);
static napi_value throw_type_error(napi_env env, const char *message);
static property_status_t read_string_property(napi_env env, napi_value object,
                                             const char *name, char **output);
static bool is_valid_branch_name(const char *branch);
static bool has_parent_segment(const char *path);
static bool is_trash_path(const char *path);
static int stage_all(git_repository *repository);
static int create_commit(git_repository *repository, git_operation_work_t *work);
static int check_workdir_clean(git_repository *repository,
                               git_operation_work_t *work);
static int pull_target_branch(git_repository *repository,
                              git_operation_work_t *work);
// v2.57：分叉（ahead>0 且 behind>0）且无冲突时自动生成 merge commit。
// 合并预检在独立内存 index 上完成，冲突或 checkout 前的任何失败都不写工作区。
static int merge_diverged_branch(git_repository *repository,
                                 git_operation_work_t *work,
                                 git_commit *local_commit,
                                 git_commit *remote_commit);
static int discard_local_to_remote(git_repository *repository,
                                   git_operation_work_t *work);
static int reattach_repository(git_operation_work_t *work);

static void initialize_libgit2(void) {
  if (git_libgit2_init() < 0) {
    g_init_result = -1;
    return;
  }
  if (git_libgit2_opts(GIT_OPT_SET_SERVER_CONNECT_TIMEOUT,
                       GIT_NETWORK_CONNECT_TIMEOUT_MS) < 0 ||
      git_libgit2_opts(GIT_OPT_SET_SERVER_TIMEOUT,
                       GIT_NETWORK_IO_TIMEOUT_MS) < 0) {
    // 没有有限超时就不让 native 网络操作继续，不能静默退回无限等待。
    g_init_result = -1;
    return;
  }
  g_init_result = 0;
}

static bool ensure_libgit2_initialized(void) {
  return pthread_once(&g_init_once, initialize_libgit2) == 0 && g_init_result >= 0;
}

static bool set_progress_number(napi_env env, napi_value object, const char *name,
                                double number) {
  napi_value value;
  return napi_create_double(env, number, &value) == napi_ok &&
         napi_set_named_property(env, object, name, value) == napi_ok;
}

static void call_progress_on_js_thread(napi_env env, napi_value callback,
                                       void *context, void *data) {
  (void)context;
  progress_event_t *event = (progress_event_t *)data;
  if (event == NULL) {
    return;
  }
  if (env != NULL && callback != NULL) {
    napi_value global;
    napi_value progress;
    bool ready = napi_get_global(env, &global) == napi_ok &&
        napi_create_object(env, &progress) == napi_ok &&
        set_progress_number(env, progress, "totalObjects", event->total_objects) &&
        set_progress_number(env, progress, "indexedObjects", event->indexed_objects) &&
        set_progress_number(env, progress, "receivedObjects", event->received_objects) &&
        set_progress_number(env, progress, "localObjects", event->local_objects) &&
        set_progress_number(env, progress, "totalDeltas", event->total_deltas) &&
        set_progress_number(env, progress, "indexedDeltas", event->indexed_deltas) &&
        set_progress_number(env, progress, "receivedBytes", (double)event->received_bytes);
    const char *phase_name = event->phase == PROGRESS_PHASE_FETCH ? "fetch" :
                             event->phase == PROGRESS_PHASE_PUSH ? "push" : NULL;
    if (ready && phase_name != NULL) {
      napi_value phase;
      ready = napi_create_string_utf8(env, phase_name, NAPI_AUTO_LENGTH, &phase) == napi_ok &&
              napi_set_named_property(env, progress, "operation", phase) == napi_ok;
    }
    if (ready) {
      (void)napi_call_function(env, global, callback, 1, &progress, NULL);
    }
  }
  free(event);
}

static int report_transfer_progress(const git_indexer_progress *stats, void *payload) {
  clone_work_t *work = (clone_work_t *)payload;
  if (clone_cancel_requested()) {
    if (work != NULL) {
      work->cancel_aborted = true;
    }
    return GIT_EUSER;
  }
  if (work == NULL || work->progress_function == NULL || stats == NULL) {
    return 0;
  }

  progress_event_t *event = (progress_event_t *)malloc(sizeof(*event));
  if (event == NULL) {
    return 0;
  }
  event->total_objects = stats->total_objects;
  event->indexed_objects = stats->indexed_objects;
  event->received_objects = stats->received_objects;
  event->local_objects = stats->local_objects;
  event->total_deltas = stats->total_deltas;
  event->indexed_deltas = stats->indexed_deltas;
  event->received_bytes = stats->received_bytes;
  event->phase = PROGRESS_PHASE_NONE;

  if (napi_call_threadsafe_function(work->progress_function, event,
                                    napi_tsfn_nonblocking) != napi_ok) {
    free(event);
  }
  return 0;
}

static void call_operation_progress_on_js_thread(napi_env env, napi_value callback,
                                                 void *context, void *data) {
  call_progress_on_js_thread(env, callback, context, data);
}

static int report_operation_progress(const git_indexer_progress *stats, void *payload) {
  git_operation_work_t *work = (git_operation_work_t *)payload;
  if (pull_cancel_requested(work)) {
    return GIT_EUSER;
  }
  if (work == NULL || work->progress_function == NULL || stats == NULL) {
    return 0;
  }

  progress_event_t *event = (progress_event_t *)malloc(sizeof(*event));
  if (event == NULL) {
    return 0;
  }
  event->total_objects = stats->total_objects;
  event->indexed_objects = stats->indexed_objects;
  event->received_objects = stats->received_objects;
  event->local_objects = stats->local_objects;
  event->total_deltas = stats->total_deltas;
  event->indexed_deltas = stats->indexed_deltas;
  event->received_bytes = stats->received_bytes;
  event->phase = work->progress_phase;
  if (napi_call_threadsafe_function(work->progress_function, event,
                                    napi_tsfn_nonblocking) != napi_ok) {
    free(event);
  }
  return 0;
}

static int report_operation_sideband_progress(const char *str, int len, void *payload) {
  (void)str;
  (void)len;
  git_operation_work_t *work = (git_operation_work_t *)payload;
  if (pull_cancel_requested(work)) {
    return GIT_EUSER;
  }
  return 0;
}

static void emit_operation_phase(git_operation_work_t *work, progress_phase_t phase) {
  if (work == NULL || work->progress_function == NULL) {
    return;
  }
  progress_event_t *event = (progress_event_t *)calloc(1, sizeof(*event));
  if (event == NULL) {
    return;
  }
  event->phase = phase;
  if (napi_call_threadsafe_function(work->progress_function, event,
                                    napi_tsfn_nonblocking) != napi_ok) {
    free(event);
  }
}

static int acquire_operation_credentials(git_credential **out, const char *url,
                                         const char *username_from_url,
                                         unsigned int allowed_types, void *payload) {
  (void)url;
  (void)username_from_url;
  git_operation_work_t *work = (git_operation_work_t *)payload;
  if (pull_cancel_requested(work)) {
    return GIT_EUSER;
  }
  if (work == NULL || work->username == NULL || work->password == NULL ||
      (allowed_types & GIT_CREDENTIAL_USERPASS_PLAINTEXT) == 0) {
    return GIT_PASSTHROUGH;
  }
  return git_credential_userpass_plaintext_new(out, work->username, work->password);
}

static int record_push_update(const char *refname, const char *status, void *payload) {
  (void)refname;
  git_operation_work_t *work = (git_operation_work_t *)payload;
  if (work == NULL || status == NULL || status[0] == '\0') {
    return 0;
  }
  const size_t length = strlen(status);
  char *copy = (char *)malloc(length + 1);
  if (copy != NULL) {
    memcpy(copy, status, length + 1);
    free(work->push_status);
    work->push_status = copy;
  }
  return 0;
}

static void capture_operation_error(git_operation_work_t *work, int result_code) {
  const git_error *error = git_error_last();
  const char *message = error != NULL && error->message != NULL
                            ? error->message
                            : "no libgit2 error detail";
  const size_t length = strlen(message);
  work->error_message = (char *)malloc(length + 1);
  if (work->error_message != NULL) {
    memcpy(work->error_message, message, length + 1);
  }
  work->result_code = result_code;
}

static bool is_https_remote(const char *url) {
  return url != NULL && strncmp(url, "https://", 8) == 0;
}

static int configure_remote_auth(git_operation_work_t *work, const char *url,
                                 git_remote_callbacks *callbacks,
                                 git_strarray *headers, char **authorization_header) {
  callbacks->credentials = acquire_operation_credentials;
  callbacks->transfer_progress = report_operation_progress;
  callbacks->sideband_progress = report_operation_sideband_progress;
  callbacks->push_update_reference = record_push_update;
  callbacks->payload = work;
  headers->strings = NULL;
  headers->count = 0;
  *authorization_header = NULL;

  if (url_has_embedded_credentials(url)) {
    return -1;
  }
  if (work->bearer_token != NULL) {
    const char prefix[] = "Authorization: Bearer ";
    const size_t token_length = strlen(work->bearer_token);
    const size_t prefix_length = sizeof(prefix) - 1;
    *authorization_header = (char *)malloc(prefix_length + token_length + 1);
    if (*authorization_header == NULL) {
      return -1;
    }
    memcpy(*authorization_header, prefix, prefix_length);
    memcpy(*authorization_header + prefix_length, work->bearer_token, token_length + 1);
    headers->strings = authorization_header;
    headers->count = 1;
  }
  return 0;
}

// 工作区干净检查（.trash 条目忽略）：返回 0 = 干净，1 = 有未提交更改（已写错误文本），-1 = 其他错误。
static int check_workdir_clean(git_repository *repository,
                               git_operation_work_t *work) {
  git_status_options status_options;
  git_status_list *status = NULL;
  if (git_status_options_init(&status_options, GIT_STATUS_OPTIONS_VERSION) < 0 ||
      git_status_list_new(&status, repository, &status_options) < 0) {
    git_status_list_free(status);
    return -1;
  }
  int state = 0;
  for (size_t i = 0; i < git_status_list_entrycount(status); i++) {
    const git_status_entry *entry = git_status_byindex(status, i);
    const char *path = NULL;
    if (entry != NULL && entry->index_to_workdir != NULL) {
      path = entry->index_to_workdir->new_file.path != NULL
                 ? entry->index_to_workdir->new_file.path
                 : entry->index_to_workdir->old_file.path;
    }
    if (path == NULL && entry != NULL && entry->head_to_index != NULL) {
      path = entry->head_to_index->new_file.path != NULL
                 ? entry->head_to_index->new_file.path
                 : entry->head_to_index->old_file.path;
    }
    if (!is_trash_path(path)) {
      work->error_message = strdup("工作区还有未提交更改，请先暂存并提交");
      state = 1;
      break;
    }
  }
  git_status_list_free(status);
  return state;
}

static int fetch_target_branch(git_remote *remote, git_operation_work_t *work,
                               const git_remote_callbacks *callbacks,
                               const git_strarray *headers) {
  git_remote_connect_options connect_options;
  if (git_remote_connect_options_init(&connect_options,
                                     GIT_REMOTE_CONNECT_OPTIONS_VERSION) < 0) {
    return -1;
  }
  connect_options.callbacks = *callbacks;
  connect_options.custom_headers = *headers;
  if (git_remote_connect_ext(remote, GIT_DIRECTION_FETCH, &connect_options) < 0) {
    return -1;
  }

  const git_remote_head **heads = NULL;
  size_t head_count = 0;
  const int list_result = git_remote_ls(&heads, &head_count, remote);
  char remote_head[MAX_ARGUMENT_BYTES + 12];
  const int remote_head_length = snprintf(remote_head, sizeof(remote_head),
                                          "refs/heads/%s", work->target_branch);
  if (remote_head_length < 0 || (size_t)remote_head_length >= sizeof(remote_head)) {
    git_remote_disconnect(remote);
    work->error_message = strdup("目标分支名过长");
    return -1;
  }
  bool branch_exists = false;
  if (list_result == 0) {
    for (size_t i = 0; i < head_count; i++) {
      if (heads[i] != NULL && heads[i]->name != NULL &&
          strcmp(heads[i]->name, remote_head) == 0) {
        branch_exists = true;
        break;
      }
    }
  }
  git_remote_disconnect(remote);
  if (list_result < 0) {
    return list_result;
  }
  if (!branch_exists) {
    work->remote_branch_exists = false;
    work->result_text = strdup("missing");
    return work->result_text != NULL ? 0 : -1;
  }
  work->remote_branch_exists = true;

  git_fetch_options fetch_options;
  if (git_fetch_options_init(&fetch_options, GIT_FETCH_OPTIONS_VERSION) < 0) {
    return -1;
  }
  fetch_options.callbacks = *callbacks;
  fetch_options.custom_headers = *headers;
  const char remote_prefix[] = "+refs/heads/";
  const char tracking_suffix[] = ":refs/remotes/origin/";
  const size_t branch_length = strlen(work->target_branch);
  const size_t refspec_length = sizeof(remote_prefix) - 1 + branch_length +
                                sizeof(tracking_suffix) - 1 + branch_length;
  char *refspec_text = (char *)malloc(refspec_length + 1);
  if (refspec_text == NULL) {
    return -1;
  }
  (void)snprintf(refspec_text, refspec_length + 1, "%s%s%s%s",
                 remote_prefix, work->target_branch, tracking_suffix, work->target_branch);
  git_strarray refspecs = { &refspec_text, 1 };
  const int fetch_result = git_remote_fetch(remote, &refspecs, &fetch_options,
                                            "fetch configured branch");
  free(refspec_text);
  if (fetch_result < 0) {
    return -1;
  }
  work->result_text = strdup("fetched");
  return work->result_text != NULL ? 0 : -1;
}

static int push_target_branch(git_repository *repository, git_remote *remote,
                              git_operation_work_t *work,
                              const git_remote_callbacks *callbacks,
                              const git_strarray *headers) {
  git_reference *head = NULL;
  git_reference *tracking = NULL;
  git_oid local_oid;
  git_oid remote_oid;
  const char *local_refname = NULL;
  int result = 0;

  if (git_repository_head(&head, repository) < 0 ||
      git_reference_name(head) == NULL ||
      strncmp(git_reference_name(head), "refs/heads/", 11) != 0 ||
      git_reference_name_to_id(&local_oid, repository, git_reference_name(head)) < 0) {
    result = -1;
    goto cleanup;
  }
  local_refname = git_reference_name(head);

  const int clean_state = check_workdir_clean(repository, work);
  if (clean_state != 0) {
    result = -1;
    goto cleanup;
  }

  char tracking_name[MAX_ARGUMENT_BYTES + 24];
  char target_refname[MAX_ARGUMENT_BYTES + 12];
  const int tracking_name_length = snprintf(tracking_name, sizeof(tracking_name),
                                            "refs/remotes/origin/%s", work->target_branch);
  const int target_refname_length = snprintf(target_refname, sizeof(target_refname),
                                             "refs/heads/%s", work->target_branch);
  if (tracking_name_length < 0 || (size_t)tracking_name_length >= sizeof(tracking_name) ||
      target_refname_length < 0 || (size_t)target_refname_length >= sizeof(target_refname)) {
    result = -1;
    goto cleanup;
  }

  if (work->remote_branch_exists) {
    int tracking_result = git_reference_lookup(&tracking, repository,
                                               tracking_name);
    if (tracking_result < 0 || git_reference_target(tracking) == NULL) {
      result = tracking_result < 0 ? tracking_result : -1;
      goto cleanup;
    }
    remote_oid = *git_reference_target(tracking);
    if (!git_oid_equal(&local_oid, &remote_oid) &&
        git_graph_descendant_of(repository, &local_oid, &remote_oid) != 1) {
      const size_t message_length = strlen(work->target_branch) + 100;
      work->error_message = (char *)malloc(message_length);
      if (work->error_message != NULL) {
        (void)snprintf(work->error_message, message_length,
                       "远端 %s 已前进且不包含本地提交；拒绝覆盖，请在 PC 端解决冲突",
                       work->target_branch);
      }
      result = -1;
      goto cleanup;
    }
  }

  git_push_options push_options;
  if (git_push_options_init(&push_options, GIT_PUSH_OPTIONS_VERSION) < 0) {
    result = -1;
    goto cleanup;
  }
  push_options.callbacks = *callbacks;
  push_options.custom_headers = *headers;
  char *refspec_text = NULL;
  const size_t refname_length = strlen(local_refname);
  const size_t suffix_length = strlen(target_refname) + 1;
  refspec_text = (char *)malloc(refname_length + suffix_length + 1);
  if (refspec_text == NULL) {
    result = -1;
    goto cleanup;
  }
  memcpy(refspec_text, local_refname, refname_length);
  refspec_text[refname_length] = ':';
  memcpy(refspec_text + refname_length + 1, target_refname,
         strlen(target_refname) + 1);
  git_strarray refspecs = { &refspec_text, 1 };
  const int push_result = git_remote_push(remote, &refspecs, &push_options);
  free(refspec_text);
  if (push_result < 0 || work->push_status != NULL) {
    if (work->push_status != NULL) {
      work->error_message = strdup(work->push_status);
    }
    result = -1;
  } else {
    git_reference_free(tracking);
    tracking = NULL;
    if (git_reference_create(&tracking, repository, tracking_name,
                             &local_oid, 1, "update after push") < 0) {
      work->error_message = strdup("远端已接收推送，但本地跟踪状态未更新；可重试推送");
      result = -1;
      goto cleanup;
    }
    char oid_text[GIT_OID_HEXSZ + 1];
    git_oid_tostr(oid_text, sizeof(oid_text), &local_oid);
    work->result_text = strdup(oid_text);
    if (work->result_text == NULL) {
      result = -1;
    }
  }
cleanup:
  if (result < 0 && work->error_message == NULL) {
    capture_operation_error(work, result);
  }
  git_reference_free(tracking);
  git_reference_free(head);
  return result;
}

static int pull_target_branch(git_repository *repository,
                              git_operation_work_t *work) {
  git_reference *head = NULL;
  git_reference *local_branch = NULL;
  git_reference *tracking = NULL;
  git_object *target = NULL;
  git_commit *local_commit = NULL;
  git_commit *remote_commit = NULL;
  git_annotated_commit *remote_annotated = NULL;
  git_oid local_oid;
  git_oid remote_oid;
  size_t ahead = 0;
  size_t behind = 0;
  int result = -1;

  char local_refname[MAX_ARGUMENT_BYTES + 12];
  char tracking_name[MAX_ARGUMENT_BYTES + 24];
  const int local_refname_length = snprintf(local_refname, sizeof(local_refname),
                                            "refs/heads/%s", work->target_branch);
  const int tracking_name_length = snprintf(tracking_name, sizeof(tracking_name),
                                            "refs/remotes/origin/%s", work->target_branch);
  if (local_refname_length < 0 || (size_t)local_refname_length >= sizeof(local_refname) ||
      tracking_name_length < 0 || (size_t)tracking_name_length >= sizeof(tracking_name)) {
    goto cleanup;
  }

  if (git_repository_head(&head, repository) < 0) {
    goto cleanup;
  }
  if (git_reference_name(head) == NULL ||
      strcmp(git_reference_name(head), local_refname) != 0) {
    work->error_message = strdup("当前分支与目标分支不一致，请先切换到目标分支再拉取");
    goto cleanup;
  }
  if (git_reference_name_to_id(&local_oid, repository, local_refname) < 0) {
    goto cleanup;
  }
  if (!work->remote_branch_exists) {
    work->error_message = strdup("远端没有目标分支，没有可拉取的内容");
    goto cleanup;
  }
  if (git_reference_lookup(&tracking, repository, tracking_name) < 0 ||
      git_reference_target(tracking) == NULL) {
    goto cleanup;
  }
  remote_oid = *git_reference_target(tracking);

  // v2.58：pull 不再要求工作区干净。是否会覆盖本地未提交改动交给 GIT_CHECKOUT_SAFE
  // 逐文件判断（不冲突的未提交改动原样保留，冲突则 cancel 且不覆盖）；分叉路径另在
  // merge_diverged_branch 内用 GIT_CHECKOUT_DRY_RUN 在生成 merge commit 前预检。
  if (git_graph_ahead_behind(&ahead, &behind, repository, &local_oid,
                             &remote_oid) < 0) {
    goto cleanup;
  }
  if (behind == 0) {
    // ahead 可能为 0（本地最新）或 >0（远端没有本地的新提交，但远端本身没前进）：
    // 两种情况都没有可并入的远端内容，统一 up-to-date。
    work->result_text = strdup("up-to-date");
    result = work->result_text != NULL ? 0 : -1;
    goto cleanup;
  }
  if (ahead > 0) {
    // v2.57：分叉且远端有新提交——无冲突自动 merge commit，冲突在内存 index 预检阶段中止。
    if (git_commit_lookup(&local_commit, repository, &local_oid) < 0 ||
        git_commit_lookup(&remote_commit, repository, &remote_oid) < 0) {
      goto cleanup;
    }
    // 防御性只读分析：正常情况下 ahead/behind 已把 UP_TO_DATE / FASTFORWARD 分流掉，
    // 这里兜底处理引用状态与 graph 计算不一致的边缘情形。
    git_merge_analysis_t analysis = 0;
    git_merge_preference_t preference = 0;
    const git_annotated_commit *their_heads[1];
    if (git_annotated_commit_lookup(&remote_annotated, repository, &remote_oid) < 0) {
      goto cleanup;
    }
    their_heads[0] = remote_annotated;
    if (git_merge_analysis(&analysis, &preference, repository, their_heads, 1) < 0) {
      goto cleanup;
    }
    if ((analysis & GIT_MERGE_ANALYSIS_UP_TO_DATE) != 0) {
      work->result_text = strdup("up-to-date");
      result = work->result_text != NULL ? 0 : -1;
      goto cleanup;
    }
    if ((analysis & GIT_MERGE_ANALYSIS_FASTFORWARD) != 0) {
      if (git_object_lookup(&target, repository, &remote_oid, GIT_OBJECT_ANY) < 0) {
        goto cleanup;
      }
      git_checkout_options ff_options;
      if (git_checkout_options_init(&ff_options, GIT_CHECKOUT_OPTIONS_VERSION) < 0) {
        goto cleanup;
      }
      ff_options.checkout_strategy = GIT_CHECKOUT_SAFE;
      if (git_checkout_tree(repository, target, &ff_options) < 0) {
        // v2.58：SAFE 因本地未提交文件会被覆盖而 cancel，给固定中文错误，交由 ETS 分类。
        work->error_message = strdup("远端更新会覆盖本地未提交的改动，拉取已中止；"
                                     "请先提交或丢弃这些改动后再拉取");
        goto cleanup;
      }
      if (git_reference_set_target(&local_branch, head, &remote_oid,
                                   "pull: fast-forward") < 0) {
        goto cleanup;
      }
      work->result_text = strdup("fast-forwarded");
      result = work->result_text != NULL ? 0 : -1;
      goto cleanup;
    }
    result = merge_diverged_branch(repository, work, local_commit, remote_commit);
    goto cleanup;
  }

  if (git_object_lookup(&target, repository, &remote_oid, GIT_OBJECT_ANY) < 0) {
    goto cleanup;
  }
  git_checkout_options checkout_options;
  if (git_checkout_options_init(&checkout_options, GIT_CHECKOUT_OPTIONS_VERSION) < 0) {
    goto cleanup;
  }
  checkout_options.checkout_strategy = GIT_CHECKOUT_SAFE;
  if (git_checkout_tree(repository, target, &checkout_options) < 0) {
    // v2.58：与上方 merge_analysis 快进分支同口径，覆盖冲突给固定中文错误而非 libgit2 原文。
    work->error_message = strdup("远端更新会覆盖本地未提交的改动，拉取已中止；"
                                 "请先提交或丢弃这些改动后再拉取");
    goto cleanup;
  }
  if (git_reference_set_target(&local_branch, head, &remote_oid,
                               "pull: fast-forward") < 0) {
    goto cleanup;
  }
  work->result_text = strdup("fast-forwarded");
  result = work->result_text != NULL ? 0 : -1;

cleanup:
  if (result < 0 && work->error_message == NULL) {
    capture_operation_error(work, result);
  }
  git_annotated_commit_free(remote_annotated);
  git_commit_free(remote_commit);
  git_commit_free(local_commit);
  git_reference_free(local_branch);
  git_object_free(target);
  git_reference_free(tracking);
  git_reference_free(head);
  return result;
}

// v2.57：分叉（ahead>0 且 behind>0）时把远端 tip 合并进本地 HEAD；v2.58 起允许脏工作区。
// 调用前提（由 pull_target_branch 保证）：两个 commit 已成功解析。v2.58 起工作区不要求干净。
// 安全边界：
//   1. git_merge_commits 只写入一个新建的内存 index，不触碰仓库 index 与工作区；
//      冲突在该阶段就被 git_index_has_conflicts 检出并中止，工作区保持拉取前状态。
//   2. 无冲突才写 tree、建 merge commit；签名身份与 create_commit 同源（work 字段），
//      身份缺失在写 tree 之前中止，绝不产生半截合并。
//   3. v2.58：建 merge commit 前先对合并结果树做 GIT_CHECKOUT_DRY_RUN 预检——脏工作区里
//      若有未提交文件会被合并结果覆盖，dry-run 即失败，在 commit 落库前中止，不留悬空
//      提交、分支 ref 不前移、工作区零改动。预检通过才建 commit，最后 GIT_CHECKOUT_SAFE 切树。
static int merge_diverged_branch(git_repository *repository,
                                 git_operation_work_t *work,
                                 git_commit *local_commit,
                                 git_commit *remote_commit) {
  git_index *merge_index = NULL;
  git_tree *local_tree = NULL;
  git_tree *remote_tree = NULL;
  git_oid merged_tree_oid;
  git_tree *merged_tree = NULL;
  git_signature *author = NULL;
  git_signature *committer = NULL;
  git_oid merge_commit_oid;
  git_commit *merge_commit = NULL;
  git_reference *local_ref = NULL;
  git_reference *updated_ref = NULL;
  const git_commit *parents[2];
  char local_refname[MAX_ARGUMENT_BYTES + 12];
  char commit_message[1024];
  int result = -1;

  const int local_refname_length = snprintf(local_refname, sizeof(local_refname),
                                            "refs/heads/%s", work->target_branch);
  if (local_refname_length < 0 || (size_t)local_refname_length >= sizeof(local_refname)) {
    goto cleanup;
  }
  const int message_length = snprintf(commit_message, sizeof(commit_message),
                                      "合并远端 %s 的更新（手机端自动合并）",
                                      work->target_branch);
  if (message_length < 0 || (size_t)message_length >= sizeof(commit_message)) {
    goto cleanup;
  }
  // 与 create_commit 同口径：身份必须来自 ETS 传入的工作字段，native 不读 config 兜底。
  if (work->author_name == NULL || work->author_name[0] == '\0' ||
      work->author_email == NULL || work->author_email[0] == '\0') {
    work->error_message = strdup("自动合并需要提交者名称和邮箱，请先在同步页填写后再拉取");
    goto cleanup;
  }

  git_merge_options merge_options;
  if (git_merge_options_init(&merge_options, GIT_MERGE_OPTIONS_VERSION) < 0) {
    goto cleanup;
  }
  // 合并结果只落在内存 index；不调用 git_merge（那会 checkout + 写仓库 index）。
  if (git_merge_commits(&merge_index, repository, local_commit, remote_commit,
                        &merge_options) < 0) {
    goto cleanup;
  }
  if (git_index_has_conflicts(merge_index)) {
    work->error_message = strdup("拉取的远端改动与本地未推送提交存在冲突，合并已中止；"
                                 "工作区未被改动，请交由 PC 处理冲突");
    goto cleanup;
  }
  if (git_index_write_tree(&merged_tree_oid, merge_index) < 0) {
    goto cleanup;
  }
  if (git_tree_lookup(&merged_tree, repository, &merged_tree_oid) < 0) {
    goto cleanup;
  }
  if (git_commit_tree(&local_tree, local_commit) < 0 ||
      git_commit_tree(&remote_tree, remote_commit) < 0) {
    goto cleanup;
  }
  // v2.58：脏工作区预检。在生成 merge commit 之前，对最终合并树做一次只检测不落盘的
  // SAFE checkout；若工作区有未提交文件会被合并结果覆盖，dry-run 即失败，此时 commit
  // 尚未创建、分支 ref 与工作区均零改动，直接中止，避免留下悬空 merge commit。
  git_checkout_options dryrun_options;
  if (git_checkout_options_init(&dryrun_options, GIT_CHECKOUT_OPTIONS_VERSION) < 0) {
    goto cleanup;
  }
  dryrun_options.checkout_strategy = GIT_CHECKOUT_SAFE | GIT_CHECKOUT_DRY_RUN;
  if (git_checkout_tree(repository, (const git_object *)merged_tree, &dryrun_options) < 0) {
    work->error_message = strdup("远端更新会覆盖本地未提交的改动，拉取已中止；"
                                 "请先提交或丢弃这些改动后再拉取");
    goto cleanup;
  }
  if (git_signature_new(&author, work->author_name, work->author_email, time(NULL), 0) < 0 ||
      git_signature_new(&committer, work->author_name, work->author_email, time(NULL), 0) < 0) {
    goto cleanup;
  }
  parents[0] = local_commit;
  parents[1] = remote_commit;
  if (git_commit_create(&merge_commit_oid, repository, local_refname, author, committer,
                        NULL, commit_message, merged_tree, 2, parents) < 0) {
    goto cleanup;
  }
  if (git_commit_lookup(&merge_commit, repository, &merge_commit_oid) < 0) {
    goto cleanup;
  }

  // 合并提交已落库，最后两步才动工作区与分支引用。
  git_checkout_options checkout_options;
  if (git_checkout_options_init(&checkout_options, GIT_CHECKOUT_OPTIONS_VERSION) < 0) {
    goto cleanup;
  }
  checkout_options.checkout_strategy = GIT_CHECKOUT_SAFE;
  if (git_checkout_tree(repository, (const git_object *)merged_tree, &checkout_options) < 0) {
    goto cleanup;
  }
  if (git_reference_lookup(&local_ref, repository, local_refname) < 0) {
    goto cleanup;
  }
  if (git_reference_set_target(&updated_ref, local_ref, &merge_commit_oid,
                               "pull: merge") < 0) {
    goto cleanup;
  }
  work->result_text = strdup("merged");
  result = work->result_text != NULL ? 0 : -1;

cleanup:
  if (result < 0 && work->error_message == NULL) {
    capture_operation_error(work, result);
  }
  git_reference_free(updated_ref);
  git_reference_free(local_ref);
  git_commit_free(merge_commit);
  git_signature_free(committer);
  git_signature_free(author);
  git_tree_free(remote_tree);
  git_tree_free(local_tree);
  git_tree_free(merged_tree);
  git_index_free(merge_index);
  return result;
}

// v2.47：丢弃本地改动并对齐远端（discard local，破坏性操作，UI 必须二次确认）。
// 调用前已完成 fetch_target_branch，跟踪引用 refs/remotes/origin/<branch> 已更新。
// 语义：
//   1. 当前分支必须就是目标分支（与 pull 同口径）；
//   2. 远端分支必须存在；
//   3. 未跟踪文件一律保留（libgit2 GIT_RESET_HARD 不删 untracked）；但若某个未跟踪
//      文件与远端目标树同名，reset 会需要写该路径，先整体中止并报出文件名，绝不静默覆盖；
//   4. git_reset HARD 移动分支 ref/HEAD/index 并把已跟踪工作区文件强制重置到远端 tip，
//      未提交修改与未推送提交一并丢弃。回收站在库外，天然不受影响。
static int discard_local_to_remote(git_repository *repository,
                                   git_operation_work_t *work) {
  git_reference *head = NULL;
  git_reference *tracking = NULL;
  git_commit *remote_commit = NULL;
  git_tree *remote_tree = NULL;
  git_status_list *status = NULL;
  git_oid remote_oid;
  int result = -1;

  char local_refname[MAX_ARGUMENT_BYTES + 12];
  char tracking_name[MAX_ARGUMENT_BYTES + 24];
  const int local_refname_length = snprintf(local_refname, sizeof(local_refname),
                                            "refs/heads/%s", work->target_branch);
  const int tracking_name_length = snprintf(tracking_name, sizeof(tracking_name),
                                            "refs/remotes/origin/%s", work->target_branch);
  if (local_refname_length < 0 || (size_t)local_refname_length >= sizeof(local_refname) ||
      tracking_name_length < 0 || (size_t)tracking_name_length >= sizeof(tracking_name)) {
    goto cleanup;
  }

  if (git_repository_head(&head, repository) < 0) {
    goto cleanup;
  }
  if (git_reference_name(head) == NULL ||
      strcmp(git_reference_name(head), local_refname) != 0) {
    work->error_message = strdup("当前分支与目标分支不一致，请先切换到目标分支再对齐远端");
    goto cleanup;
  }
  if (!work->remote_branch_exists) {
    work->error_message = strdup("远端没有目标分支，无法对齐");
    goto cleanup;
  }
  if (git_reference_lookup(&tracking, repository, tracking_name) < 0 ||
      git_reference_target(tracking) == NULL) {
    goto cleanup;
  }
  remote_oid = *git_reference_target(tracking);
  if (git_commit_lookup(&remote_commit, repository, &remote_oid) < 0 ||
      git_commit_tree(&remote_tree, remote_commit) < 0) {
    goto cleanup;
  }

  // 未跟踪碰撞检查：先于任何 reset 调用，命中即中止，保证库零改动。
  git_status_options status_options;
  if (git_status_options_init(&status_options, GIT_STATUS_OPTIONS_VERSION) < 0) {
    goto cleanup;
  }
  status_options.show = GIT_STATUS_SHOW_WORKDIR_ONLY;
  status_options.flags = GIT_STATUS_OPT_INCLUDE_UNTRACKED |
                         GIT_STATUS_OPT_RECURSE_UNTRACKED_DIRS;
  if (git_status_list_new(&status, repository, &status_options) < 0) {
    goto cleanup;
  }
  for (size_t i = 0; i < git_status_list_entrycount(status); i++) {
    const git_status_entry *entry = git_status_byindex(status, i);
    if (entry == NULL || entry->index_to_workdir == NULL ||
        (entry->status & GIT_STATUS_WT_NEW) == 0) {
      continue;
    }
    const char *path = entry->index_to_workdir->new_file.path;
    if (path == NULL || is_trash_path(path)) {
      continue;
    }
    git_tree_entry *same_name = NULL;
    const int lookup_result = git_tree_entry_bypath(&same_name, remote_tree, path);
    if (lookup_result == 0) {
      git_tree_entry_free(same_name);
      work->error_message = format_text(
        "未跟踪文件 %s 与远端内容同名，已中止；请改名或移走该文件后重试", path);
      goto cleanup;
    }
    if (lookup_result != GIT_ENOTFOUND) {
      goto cleanup;
    }
  }
  git_status_list_free(status);
  status = NULL;

  if (git_reset(repository, (git_object *)remote_commit, GIT_RESET_HARD, NULL) < 0) {
    goto cleanup;
  }
  work->result_text = strdup("discarded");
  result = work->result_text != NULL ? 0 : -1;

cleanup:
  if (result < 0 && work->error_message == NULL) {
    capture_operation_error(work, result);
  }
  git_status_list_free(status);
  git_tree_free(remote_tree);
  git_commit_free(remote_commit);
  git_reference_free(tracking);
  git_reference_free(head);
  return result;
}

// v2.10：重新关联远端（reattach）。应用备份不含 .git（v2.10 起无条件排除），
// 恢复出的 Git 库缺仓库元数据，本操作在原目录重建 .git 并接回远端：
//   1. 仓库打不开 → git_repository_init；打开成功且 HEAD 未生（unborn）→ 幂等续跑
//      （上次网络/认证失败留下的半成品 .git，重试不报错）；
//      打开成功且 HEAD 已有提交 → 拒绝（已是可用仓库，重做会掩盖既有状态）；
//   2. origin 缺失则 git_remote_create，已存在则 git_remote_set_url 指向 remoteUrl；
//   3. 复用 fetch_target_branch：远端必须存在 refs/heads/<targetBranch>，
//      缺失报「远端没有分支 X」；fetch 进 refs/remotes/origin/<targetBranch>；
//   4. git_branch_create（force=1 幂等）在 refs/heads/<targetBranch> 指向远端跟踪分支，
//      git_repository_set_head 切过去；
//   5. index 对齐：显式 git_index_read_tree(HEAD 树) + git_index_write——
//      不用 git_reset（会按 reset 语义动工作区），本地笔记文件零改动，
//      对远端表现为「未提交改动」，之后走既有 stage/commit/push。
// 失败保留半成品 .git（不递归删除用户数据），原地重试幂等。
static int reattach_repository(git_operation_work_t *work) {
  git_repository *repository = NULL;
  git_remote *remote = NULL;
  git_reference *tracking_ref = NULL;
  git_reference *branch_ref = NULL;
  git_reference *head_ref = NULL;
  git_commit *target_commit = NULL;
  git_commit *head_commit = NULL;
  git_tree *head_tree = NULL;
  git_index *index = NULL;
  char *authorization_header = NULL;
  git_strarray headers = { NULL, 0 };
  int result = -1;

  if (git_repository_open_ext(&repository, work->repository_path,
                              GIT_REPOSITORY_OPEN_NO_SEARCH, NULL) < 0) {
    git_repository_free(repository);
    repository = NULL;
    if (git_repository_init(&repository, work->repository_path, 0) < 0) {
      capture_operation_error(work, -1);
      return -1;
    }
  } else {
    const int unborn = git_repository_head_unborn(repository);
    if (unborn < 0) {
      capture_operation_error(work, -1);
      git_repository_free(repository);
      return -1;
    }
    if (unborn == 0) {
      work->error_message = strdup("已存在可用的 Git 仓库，无需重新关联");
      git_repository_free(repository);
      return -1;
    }
  }

  const char *url = work->remote_url;
  if (is_https_remote(url)) {
    const char *ca_file = work->ca_file != NULL ? work->ca_file
                                                : OPENHARMONY_SYSTEM_CA_FILE;
    if (git_libgit2_opts(GIT_OPT_SET_SSL_CERT_LOCATIONS, ca_file, NULL) < 0) {
      goto cleanup;
    }
  }
  // origin：已存在则改指 remoteUrl（git_remote_set_url 写配置，内存 remote 对象
  // 不受影响，须重查拿到新 URL），缺失则创建。
  if (git_remote_set_url(repository, "origin", url) == 0) {
    if (git_remote_lookup(&remote, repository, "origin") < 0) {
      goto cleanup;
    }
  } else if (git_remote_create(&remote, repository, "origin", url) < 0) {
    goto cleanup;
  }

  git_remote_callbacks callbacks;
  memset(&callbacks, 0, sizeof(callbacks));
  callbacks.version = GIT_REMOTE_CALLBACKS_VERSION;
  if (configure_remote_auth(work, url, &callbacks, &headers,
                            &authorization_header) < 0) {
    work->error_message = strdup("remote URL or authentication options are invalid");
    goto cleanup;
  }
  work->progress_phase = PROGRESS_PHASE_FETCH;
  emit_operation_phase(work, PROGRESS_PHASE_FETCH);
  if (fetch_target_branch(remote, work, &callbacks, &headers) < 0) {
    goto cleanup;
  }
  if (!work->remote_branch_exists) {
    const size_t size = strlen(work->target_branch) + 64;
    char *message = (char *)malloc(size);
    if (message != NULL) {
      (void)snprintf(message, size, "远端没有分支 %s，无法重新关联",
                     work->target_branch);
      work->error_message = message;
    }
    goto cleanup;
  }

  char tracking_name[MAX_ARGUMENT_BYTES + 24];
  char head_refname[MAX_ARGUMENT_BYTES + 12];
  const int tracking_length = snprintf(tracking_name, sizeof(tracking_name),
                                       "refs/remotes/origin/%s", work->target_branch);
  const int head_length = snprintf(head_refname, sizeof(head_refname),
                                   "refs/heads/%s", work->target_branch);
  if (tracking_length < 0 || (size_t)tracking_length >= sizeof(tracking_name) ||
      head_length < 0 || (size_t)head_length >= sizeof(head_refname)) {
    goto cleanup;
  }
  if (git_reference_lookup(&tracking_ref, repository, tracking_name) < 0 ||
      git_reference_target(tracking_ref) == NULL ||
      git_commit_lookup(&target_commit, repository,
                        git_reference_target(tracking_ref)) < 0) {
    goto cleanup;
  }
  if (git_branch_create(&branch_ref, repository, work->target_branch,
                        target_commit, 1) < 0) {
    goto cleanup;
  }
  if (git_repository_set_head(repository, head_refname) < 0) {
    goto cleanup;
  }

  if (git_repository_head(&head_ref, repository) < 0 ||
      git_reference_target(head_ref) == NULL ||
      git_commit_lookup(&head_commit, repository,
                        git_reference_target(head_ref)) < 0 ||
      git_commit_tree(&head_tree, head_commit) < 0) {
    goto cleanup;
  }
  if (git_repository_index(&index, repository) < 0 ||
      git_index_read_tree(index, head_tree) < 0 ||
      git_index_write(index) < 0) {
    goto cleanup;
  }
  work->result_text = strdup("reattached");
  result = work->result_text != NULL ? 0 : -1;

cleanup:
  if (result < 0 && work->error_message == NULL) {
    capture_operation_error(work, result);
  }
  free(authorization_header);
  git_index_free(index);
  git_tree_free(head_tree);
  git_commit_free(head_commit);
  git_commit_free(target_commit);
  git_reference_free(head_ref);
  git_reference_free(branch_ref);
  git_reference_free(tracking_ref);
  git_remote_free(remote);
  git_repository_free(repository);
  return result;
}

static void free_git_operation(git_operation_work_t *work) {
  free(work->operation);
  free(work->repository_path);
  free(work->remote_url);
  free(work->target_branch);
  free(work->username);
  free(work->password);
  free(work->bearer_token);
  free(work->ca_file);
  free(work->message);
  free(work->author_name);
  free(work->author_email);
  free(work->result_text);
  free(work->error_message);
  free(work->push_status);
  free(work);
}

static void execute_git_operation(napi_env env, void *data) {
  (void)env;
  git_operation_work_t *work = (git_operation_work_t *)data;
  git_repository *repository = NULL;
  git_remote *remote = NULL;
  char *authorization_header = NULL;
  git_strarray headers = { NULL, 0 };
  int result = -1;

  if (!ensure_libgit2_initialized()) {
    work->result_code = -1;
    return;
  }
  pthread_mutex_lock(&g_clone_mutex);
  // reattach 仓库可能还不存在（缺 .git），必须在 git_repository_open_ext 之前分流，
  // 由 reattach_repository 自行 init / open / 幂等续跑。
  if (strcmp(work->operation, "reattach") == 0) {
    result = reattach_repository(work);
    goto operation_failed;
  }
  if (git_repository_open_ext(&repository, work->repository_path,
                              GIT_REPOSITORY_OPEN_NO_SEARCH, NULL) < 0) {
    capture_operation_error(work, -1);
    goto cleanup;
  }

  // 排队期间已取消的拉取在打开仓库后、进入任何网络或本地操作前就结束。
  if (pull_cancel_requested(work)) {
    mark_pull_cancelled(work, GIT_EUSER);
    result = GIT_EUSER;
    goto operation_failed;
  }
  if (strcmp(work->operation, "stage") == 0) {
    result = stage_all(repository);
  } else if (strcmp(work->operation, "commit") == 0) {
    result = create_commit(repository, work);
  } else if (strcmp(work->operation, "fetch") == 0 ||
             strcmp(work->operation, "push") == 0 ||
             strcmp(work->operation, "pull") == 0 ||
             strcmp(work->operation, "discardLocal") == 0) {
    if (git_remote_lookup(&remote, repository, "origin") < 0) {
      result = -1;
      goto operation_failed;
    }
    const char *url = git_remote_url(remote);
    if (url == NULL) {
      work->error_message = strdup("origin remote has no URL");
      result = -1;
      goto operation_failed;
    }
    if (is_https_remote(url)) {
      const char *ca_file = work->ca_file != NULL
                                ? work->ca_file
                                : OPENHARMONY_SYSTEM_CA_FILE;
      if (git_libgit2_opts(GIT_OPT_SET_SSL_CERT_LOCATIONS, ca_file, NULL) < 0) {
        result = -1;
        goto operation_failed;
      }
    }
    git_remote_callbacks callbacks;
    memset(&callbacks, 0, sizeof(callbacks));
    callbacks.version = GIT_REMOTE_CALLBACKS_VERSION;
    if (configure_remote_auth(work, url, &callbacks, &headers,
                              &authorization_header) < 0) {
      work->error_message = strdup("remote URL or authentication options are invalid");
      result = -1;
      goto operation_failed;
    }
    work->progress_phase = PROGRESS_PHASE_FETCH;
    emit_operation_phase(work, PROGRESS_PHASE_FETCH);
    result = fetch_target_branch(remote, work, &callbacks, &headers);
    // 回调触发或取消恰好在 fetch 返回之间到达，都由同一个取消代次识别；优先报告取消。
    if (result != 0 && pull_cancel_requested(work)) {
      mark_pull_cancelled(work, GIT_EUSER);
      result = GIT_EUSER;
      goto operation_failed;
    }
    if (result == 0 && strcmp(work->operation, "push") == 0) {
      free(work->result_text);
      work->result_text = NULL;
      work->progress_phase = PROGRESS_PHASE_PUSH;
      emit_operation_phase(work, PROGRESS_PHASE_PUSH);
      result = push_target_branch(repository, remote, work, &callbacks, &headers);
    } else if (result == 0 && strcmp(work->operation, "pull") == 0) {
      // fetch 成功后的最后一个可取消点：马上进入本地 checkout/合并/引用更新后不再检查取消。
      if (pull_cancel_requested(work)) {
        mark_pull_cancelled(work, GIT_EUSER);
        result = GIT_EUSER;
        goto operation_failed;
      }
      free(work->result_text);
      work->result_text = NULL;
      result = pull_target_branch(repository, work);
    } else if (result == 0 && strcmp(work->operation, "discardLocal") == 0) {
      free(work->result_text);
      work->result_text = NULL;
      result = discard_local_to_remote(repository, work);
    }
  } else {
    work->error_message = strdup("unsupported Git operation");
    result = -1;
  }

operation_failed:
  if (result < 0 && work->error_message == NULL) {
    capture_operation_error(work, result);
  }
  work->result_code = result;

cleanup:
  free(authorization_header);
  git_remote_free(remote);
  git_repository_free(repository);
  pthread_mutex_unlock(&g_clone_mutex);
}

static void complete_git_operation(napi_env env, napi_status status, void *data) {
  git_operation_work_t *work = (git_operation_work_t *)data;
  napi_value value;
  if (status == napi_ok && work->result_code == 0 && work->result_text != NULL &&
      napi_create_string_utf8(env, work->result_text, NAPI_AUTO_LENGTH, &value) == napi_ok) {
    napi_resolve_deferred(env, work->deferred, value);
  } else if (status == napi_ok && work->result_code == 0 &&
             napi_create_string_utf8(env, "ok", NAPI_AUTO_LENGTH, &value) == napi_ok) {
    napi_resolve_deferred(env, work->deferred, value);
  } else {
    const char *operation = work->operation != NULL ? work->operation : "operation";
    const char *detail = work->error_message != NULL ? work->error_message : "unknown error";
    char *text = format_text("libgit2 %s failed (code %d): %s", operation,
                             status == napi_ok ? work->result_code : -3, detail);
    napi_value message;
    napi_value error;
    const char *message_text = text != NULL ? text : detail;
    if (napi_create_string_utf8(env, message_text, NAPI_AUTO_LENGTH, &message) == napi_ok &&
        napi_create_error(env, NULL, message, &error) == napi_ok) {
      napi_reject_deferred(env, work->deferred, error);
    }
    free(text);
  }
  if (work->progress_function != NULL) {
    (void)napi_release_threadsafe_function(work->progress_function, napi_tsfn_release);
  }
  napi_delete_async_work(env, work->async_work);
  free_git_operation(work);
}

static napi_value git_action_async(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value argv[1];
  napi_value promise;
  napi_value resource_name;
  napi_value progress_callback = NULL;
  bool has_progress_callback = false;
  bool progress_enabled = false;
  property_status_t operation_status;
  property_status_t path_status;
  property_status_t remote_url_status;
  property_status_t target_branch_status;
  property_status_t username_status;
  property_status_t password_status;
  property_status_t bearer_status;
  property_status_t ca_status;
  property_status_t message_status;
  property_status_t author_name_status;
  property_status_t author_email_status;

  if (napi_get_cb_info(env, info, &argc, argv, NULL, NULL) != napi_ok || argc != 1) {
    return throw_type_error(env, "gitAction expects one options object");
  }
  napi_valuetype options_type;
  if (napi_typeof(env, argv[0], &options_type) != napi_ok || options_type != napi_object) {
    return throw_type_error(env, "gitAction options must be an object");
  }
  git_operation_work_t *work = (git_operation_work_t *)calloc(1, sizeof(*work));
  if (work == NULL) {
    return throw_type_error(env, "could not allocate Git operation");
  }
  work->env = env;
  operation_status = read_string_property(env, argv[0], "operation", &work->operation);
  path_status = read_string_property(env, argv[0], "repositoryPath", &work->repository_path);
  remote_url_status = read_string_property(env, argv[0], "remoteUrl", &work->remote_url);
  target_branch_status = read_string_property(env, argv[0], "targetBranch", &work->target_branch);
  username_status = read_string_property(env, argv[0], "username", &work->username);
  password_status = read_string_property(env, argv[0], "password", &work->password);
  bearer_status = read_string_property(env, argv[0], "bearerToken", &work->bearer_token);
  ca_status = read_string_property(env, argv[0], "caFile", &work->ca_file);
  message_status = read_string_property(env, argv[0], "message", &work->message);
  author_name_status = read_string_property(env, argv[0], "authorName", &work->author_name);
  author_email_status = read_string_property(env, argv[0], "authorEmail", &work->author_email);
  if (napi_has_named_property(env, argv[0], "onProgress", &has_progress_callback) != napi_ok) {
    free_git_operation(work);
    return throw_type_error(env, "could not read onProgress callback");
  }
  if (has_progress_callback) {
    napi_valuetype progress_type;
    if (napi_get_named_property(env, argv[0], "onProgress", &progress_callback) != napi_ok ||
        napi_typeof(env, progress_callback, &progress_type) != napi_ok ||
        (progress_type != napi_undefined && progress_type != napi_function)) {
      free_git_operation(work);
      return throw_type_error(env, "onProgress must be a function");
    }
    progress_enabled = progress_type == napi_function;
  }
  if (operation_status == PROPERTY_READ_ERROR || path_status == PROPERTY_READ_ERROR ||
      remote_url_status == PROPERTY_READ_ERROR ||
      target_branch_status == PROPERTY_READ_ERROR ||
      username_status == PROPERTY_READ_ERROR || password_status == PROPERTY_READ_ERROR ||
      bearer_status == PROPERTY_READ_ERROR || ca_status == PROPERTY_READ_ERROR ||
      message_status == PROPERTY_READ_ERROR || author_name_status == PROPERTY_READ_ERROR ||
      author_email_status == PROPERTY_READ_ERROR) {
    free_git_operation(work);
    return throw_type_error(env, "Git operation values must be strings no longer than 8192 bytes");
  }
  if (target_branch_status == PROPERTY_MISSING) {
    work->target_branch = strdup("xt2");
    if (work->target_branch == NULL) {
      free_git_operation(work);
      return throw_type_error(env, "could not allocate target branch");
    }
  }
  if (operation_status != PROPERTY_PRESENT || path_status != PROPERTY_PRESENT ||
      work->repository_path[0] != '/' || has_parent_segment(work->repository_path) ||
      !is_valid_branch_name(work->target_branch) ||
      (username_status == PROPERTY_PRESENT) != (password_status == PROPERTY_PRESENT) ||
      (username_status == PROPERTY_PRESENT &&
       (work->username[0] == '\0' || work->password[0] == '\0')) ||
      (bearer_status == PROPERTY_PRESENT &&
       (work->bearer_token[0] == '\0' || username_status == PROPERTY_PRESENT)) ||
      (strcmp(work->operation, "stage") != 0 && strcmp(work->operation, "commit") != 0 &&
       strcmp(work->operation, "fetch") != 0 && strcmp(work->operation, "push") != 0 &&
       strcmp(work->operation, "pull") != 0 &&
       strcmp(work->operation, "discardLocal") != 0 &&
       strcmp(work->operation, "reattach") != 0)) {
    free_git_operation(work);
    return throw_type_error(env, "invalid Git operation options");
  }
  if (strcmp(work->operation, "commit") == 0 &&
      (message_status != PROPERTY_PRESENT || author_name_status != PROPERTY_PRESENT ||
       author_email_status != PROPERTY_PRESENT)) {
    free_git_operation(work);
    return throw_type_error(env, "commit requires message, authorName and authorEmail");
  }
  // v2.10：reattach 必须给 HTTP(S) remoteUrl，且与 clone 同口径拒绝内嵌凭据。
  if (strcmp(work->operation, "reattach") == 0) {
    if (remote_url_status != PROPERTY_PRESENT || work->remote_url[0] == '\0' ||
        (strncmp(work->remote_url, "https://", 8) != 0 &&
         strncmp(work->remote_url, "http://", 7) != 0)) {
      free_git_operation(work);
      return throw_type_error(env, "reattach requires an HTTP(S) remoteUrl");
    }
    if (url_has_embedded_credentials(work->remote_url)) {
      free_git_operation(work);
      return throw_type_error(env, "credentials must be passed separately from the remote URL");
    }
  }
  if (ca_status == PROPERTY_PRESENT &&
      (work->ca_file[0] != '/' || access(work->ca_file, R_OK) != 0)) {
    free_git_operation(work);
    return throw_type_error(env, "caFile override must be an absolute readable path");
  }
  work->pull_cancel_generation = current_pull_cancel_generation();
  if (napi_create_promise(env, &work->deferred, &promise) != napi_ok ||
      napi_create_string_utf8(env, "libgit2.operation", NAPI_AUTO_LENGTH,
                              &resource_name) != napi_ok) {
    free_git_operation(work);
    return throw_type_error(env, "could not create Git operation promise");
  }
  if (progress_enabled &&
      napi_create_threadsafe_function(env, progress_callback, NULL, resource_name,
                                      32, 1, NULL, NULL, NULL,
                                      call_operation_progress_on_js_thread,
                                      &work->progress_function) != napi_ok) {
    free_git_operation(work);
    return throw_type_error(env, "could not create progress callback");
  }
  if (napi_create_async_work(env, NULL, resource_name, execute_git_operation,
                             complete_git_operation, work, &work->async_work) != napi_ok) {
    if (work->progress_function != NULL) {
      (void)napi_release_threadsafe_function(work->progress_function, napi_tsfn_release);
    }
    free_git_operation(work);
    return throw_type_error(env, "could not create async Git operation");
  }
  if (napi_queue_async_work(env, work->async_work) != napi_ok) {
    napi_delete_async_work(env, work->async_work);
    if (work->progress_function != NULL) {
      (void)napi_release_threadsafe_function(work->progress_function, napi_tsfn_release);
    }
    free_git_operation(work);
    return throw_type_error(env, "could not queue async Git operation");
  }
  return promise;
}

static int skip_trash_path(const char *path, const char *matched_pathspec, void *payload) {
  (void)matched_pathspec;
  (void)payload;
  return is_trash_path(path) ? 1 : 0;
}

static int keep_trash_index_entry(const char *path, const char *matched_pathspec,
                                  void *payload) {
  (void)matched_pathspec;
  (void)payload;
  return is_trash_path(path) ? 1 : 0;
}

static int stage_all(git_repository *repository) {
  git_index *index = NULL;
  if (git_repository_index(&index, repository) < 0) {
    return -1;
  }
  int remove_result = git_index_remove_all(index, NULL, keep_trash_index_entry, NULL);
  if (remove_result < 0 && remove_result != GIT_ENOTFOUND) {
    git_index_free(index);
    return remove_result;
  }
  int result = git_index_add_all(index, NULL, GIT_INDEX_ADD_DEFAULT,
                                 skip_trash_path, NULL);
  if (result == 0) {
    result = git_index_write(index);
  }
  git_index_free(index);
  return result;
}

static int create_commit(git_repository *repository, git_operation_work_t *work) {
  git_index *index = NULL;
  git_diff *staged_diff = NULL;
  git_tree *tree = NULL;
  git_tree *parent_tree = NULL;
  git_commit *parent = NULL;
  git_signature *author = NULL;
  git_signature *committer = NULL;
  git_reference *head = NULL;
  git_oid tree_oid;
  git_oid commit_oid;
  int result = -1;

  if (work->message == NULL || work->message[0] == '\0' ||
      work->author_name == NULL || work->author_name[0] == '\0' ||
      work->author_email == NULL || work->author_email[0] == '\0') {
    work->error_message = strdup("提交需要填写提交说明、作者名和邮箱");
    return -1;
  }
  if (git_repository_index(&index, repository) < 0) {
    goto cleanup;
  }
  int head_unborn = git_repository_head_unborn(repository);
  if (head_unborn < 0) {
    goto cleanup;
  }
  if (head_unborn == 0) {
    if (git_repository_head(&head, repository) < 0 ||
        git_reference_target(head) == NULL ||
        git_commit_lookup(&parent, repository, git_reference_target(head)) < 0) {
      goto cleanup;
    }
    if (git_commit_tree(&parent_tree, parent) < 0 || git_tree_id(parent_tree) == NULL) {
      goto cleanup;
    }
  }
  if (git_diff_tree_to_index(&staged_diff, repository, parent_tree, index, NULL) < 0) {
    goto cleanup;
  }
  for (size_t i = 0; i < git_diff_num_deltas(staged_diff); i++) {
    const git_diff_delta *delta = git_diff_get_delta(staged_diff, i);
    if (delta != NULL &&
        (is_trash_path(delta->old_file.path) || is_trash_path(delta->new_file.path))) {
      work->error_message = strdup("暂存区含 .trash 更改，请先取消这些暂存更改");
      goto cleanup;
    }
  }
  if (git_index_write_tree(&tree_oid, index) < 0 ||
      git_tree_lookup(&tree, repository, &tree_oid) < 0) {
    goto cleanup;
  }
  if (head_unborn == 0) {
    if (git_oid_equal(git_tree_id(parent_tree), &tree_oid)) {
      work->error_message = strdup("没有新的已暂存更改");
      goto cleanup;
    }
  }
  if (git_signature_new(&author, work->author_name, work->author_email, time(NULL), 0) < 0 ||
      git_signature_new(&committer, work->author_name, work->author_email, time(NULL), 0) < 0) {
    goto cleanup;
  }
  const git_commit *parents[1];
  size_t parent_count = 0;
  if (parent != NULL) {
    parents[0] = parent;
    parent_count = 1;
  }
  if (git_commit_create(&commit_oid, repository, "HEAD", author, committer, NULL,
                        work->message, tree, parent_count,
                        parent_count > 0 ? parents : NULL) < 0) {
    goto cleanup;
  }
  char oid_text[GIT_OID_HEXSZ + 1];
  git_oid_tostr(oid_text, sizeof(oid_text), &commit_oid);
  work->result_text = strdup(oid_text);
  result = work->result_text != NULL ? 0 : -1;

cleanup:
  if (result < 0 && work->error_message == NULL) {
    capture_operation_error(work, result);
  }
  git_reference_free(head);
  git_diff_free(staged_diff);
  git_signature_free(committer);
  git_signature_free(author);
  git_tree_free(parent_tree);
  git_commit_free(parent);
  git_tree_free(tree);
  git_index_free(index);
  return result;
}

static void capture_clone_error(clone_work_t *work, int result_code) {
  const git_error *error = git_error_last();
  const char *message = error != NULL && error->message != NULL
                            ? error->message
                            : "no libgit2 error detail";
  size_t length = strlen(message);
  work->error_message = (char *)malloc(length + 1);
  if (work->error_message != NULL) {
    memcpy(work->error_message, message, length + 1);
    char diagnostic[320];
    const int diagnostic_length = snprintf(
        diagnostic, sizeof(diagnostic),
        " [libgit2_result_code=%d; libgit2_error_class=%d; auth_callback=%s; calls=%u; allowed_types=0x%X; "
        "userpass_allowed=%s; username=%s; password=%s; bearer=%s]",
        result_code,
        error != NULL ? error->klass : -1,
        work->auth_callback_invoked ? "called" : "not_called",
        work->auth_callback_calls,
        work->auth_callback_allowed_types,
        (work->auth_callback_allowed_types & GIT_CREDENTIAL_USERPASS_PLAINTEXT) != 0
            ? "yes" : "no",
        work->auth_username_present ? "present" : "missing",
        work->auth_password_present ? "present" : "missing",
        work->auth_bearer_present ? "present" : "missing");
    if (diagnostic_length >= 0 && (size_t)diagnostic_length < sizeof(diagnostic)) {
      char *expanded = (char *)realloc(work->error_message, length + (size_t)diagnostic_length + 1);
      if (expanded != NULL) {
        memcpy(expanded + length, diagnostic, (size_t)diagnostic_length + 1);
        work->error_message = expanded;
      }
    }
  }
  work->result_code = result_code;
}

static napi_value throw_type_error(napi_env env, const char *message) {
  napi_throw_type_error(env, NULL, message);
  return NULL;
}

static napi_value throw_git_error(napi_env env, const char *operation) {
  const git_error *git_error = git_error_last();
  const char *detail = git_error != NULL && git_error->message != NULL
                           ? git_error->message
                           : "unknown libgit2 error";
  char *text = format_text("%s: %s", operation, detail);
  napi_value message;
  napi_value error;
  const char *message_text = text != NULL ? text : detail;
  if (napi_create_string_utf8(env, message_text, NAPI_AUTO_LENGTH, &message) == napi_ok &&
      napi_create_error(env, NULL, message, &error) == napi_ok) {
    free(text);
    (void)napi_throw(env, error);
    return NULL;
  }
  free(text);
  return throw_type_error(env, operation);
}

static property_status_t read_string_property(napi_env env, napi_value object,
                                              const char *name, char **output) {
  bool has_property = false;
  napi_value value;
  napi_valuetype type;
  size_t length = 0;

  *output = NULL;
  if (napi_has_named_property(env, object, name, &has_property) != napi_ok) {
    return PROPERTY_READ_ERROR;
  }
  if (!has_property) {
    return PROPERTY_MISSING;
  }
  if (napi_get_named_property(env, object, name, &value) != napi_ok ||
      napi_typeof(env, value, &type) != napi_ok) {
    return PROPERTY_READ_ERROR;
  }
  if (type != napi_string ||
      napi_get_value_string_utf8(env, value, NULL, 0, &length) != napi_ok ||
      length > MAX_ARGUMENT_BYTES) {
    return PROPERTY_READ_ERROR;
  }

  char *text = (char *)malloc(length + 1);
  if (text == NULL) {
    return PROPERTY_READ_ERROR;
  }
  size_t copied = 0;
  if (napi_get_value_string_utf8(env, value, text, length + 1, &copied) != napi_ok ||
      copied != length) {
    free(text);
    return PROPERTY_READ_ERROR;
  }
  *output = text;
  return PROPERTY_PRESENT;
}

static bool is_valid_branch_name(const char *branch) {
  if (!ensure_libgit2_initialized()) {
    return false;
  }
  if (branch == NULL || branch[0] == '\0' || strcmp(branch, "HEAD") == 0 ||
      branch[0] == '/' || branch[0] == '.' || branch[0] == '-') {
    return false;
  }
  const size_t length = strlen(branch);
  if (length == 0 || length > 400 || branch[length - 1] == '/' ||
      branch[length - 1] == '.' ||
      (length >= 5 && strcmp(branch + length - 5, ".lock") == 0)) {
    return false;
  }
  size_t codepoints = 0;
  for (size_t i = 0; i < length; i++) {
    if (((unsigned char)branch[i] & 0xc0) != 0x80 && ++codepoints > 100) {
      return false;
    }
  }
  char refname[MAX_ARGUMENT_BYTES + 12];
  const int refname_length = snprintf(refname, sizeof(refname), "refs/heads/%s", branch);
  return refname_length >= 0 && (size_t)refname_length < sizeof(refname) &&
         git_reference_is_valid_name(refname) == 1;
}

static bool has_parent_segment(const char *path) {
  const char *segment = path;
  for (const char *cursor = path;; ++cursor) {
    if (*cursor == '/' || *cursor == '\0') {
      if ((cursor - segment) == 2 && segment[0] == '.' && segment[1] == '.') {
        return true;
      }
      if (*cursor == '\0') {
        return false;
      }
      segment = cursor + 1;
    }
  }
}

static bool url_has_embedded_credentials(const char *url) {
  const char *scheme = strstr(url, "://");
  if (scheme == NULL) {
    return true;
  }
  const char *authority = scheme + 3;
  const char *authority_end = strpbrk(authority, "/?#");
  if (authority_end == NULL) {
    authority_end = url + strlen(url);
  }
  return memchr(authority, '@', (size_t)(authority_end - authority)) != NULL;
}

static int acquire_credentials(git_credential **out, const char *url,
                               const char *username_from_url,
                               unsigned int allowed_types, void *payload) {
  (void)url;
  (void)username_from_url;
  clone_work_t *work = (clone_work_t *)payload;
  if (clone_cancel_requested()) {
    if (work != NULL) {
      work->cancel_aborted = true;
    }
    return GIT_EUSER;
  }
  if (work != NULL) {
    work->auth_callback_invoked = true;
    work->auth_callback_calls++;
    work->auth_callback_allowed_types = allowed_types;
    work->auth_username_present = work->username != NULL && work->username[0] != '\0';
    work->auth_password_present = work->password != NULL && work->password[0] != '\0';
    work->auth_bearer_present = work->bearer_token != NULL && work->bearer_token[0] != '\0';
  }
  if (work == NULL || work->username == NULL || work->password == NULL ||
      (allowed_types & GIT_CREDENTIAL_USERPASS_PLAINTEXT) == 0) {
    return GIT_PASSTHROUGH;
  }
  return git_credential_userpass_plaintext_new(out, work->username, work->password);
}

/**
 * 克隆前轻量预检：连接远端并列出引用，确认用户填写的分支是否存在于远端。
 * 只拉引用列表，不下载任何对象。返回：
 *   0  = 分支存在
 *   1  = 分支不存在
 *  <0 = 连接/认证失败（交由后续 git_clone 产生更精确的错误）
 * out_branches 非 NULL 时，写入逗号分隔的远端分支名（refs/heads/ 之后部分）。
 */
static int clone_check_remote_branch(clone_work_t *work,
                                    const git_remote_callbacks *callbacks,
                                    const git_strarray *headers,
                                    char *out_branches, size_t out_size) {
  if (out_branches != NULL && out_size > 0) {
    out_branches[0] = '\0';
  }
  git_remote *remote = NULL;
  if (git_remote_create_detached(&remote, work->url) < 0) {
    return -1;
  }
  git_remote_connect_options connect_options;
  if (git_remote_connect_options_init(&connect_options,
                                      GIT_REMOTE_CONNECT_OPTIONS_VERSION) < 0) {
    git_remote_free(remote);
    return -1;
  }
  connect_options.callbacks = *callbacks;
  connect_options.custom_headers = *headers;
  if (git_remote_connect_ext(remote, GIT_DIRECTION_FETCH, &connect_options) < 0) {
    git_remote_free(remote);
    return -1;
  }
  const git_remote_head **heads = NULL;
  size_t head_count = 0;
  const int list_result = git_remote_ls(&heads, &head_count, remote);
  int result = -1;
  if (list_result == 0) {
    char wanted[MAX_ARGUMENT_BYTES + 12];
    const int wanted_length = snprintf(wanted, sizeof(wanted),
                                       "refs/heads/%s", work->branch);
    bool exists = false;
    if (wanted_length >= 0 && (size_t)wanted_length < sizeof(wanted)) {
      size_t collected = 0;
      for (size_t i = 0; i < head_count; i++) {
        if (heads[i] == NULL || heads[i]->name == NULL) {
          continue;
        }
        if (strcmp(heads[i]->name, wanted) == 0) {
          exists = true;
        }
        if (out_branches != NULL && out_size > 1 &&
            strncmp(heads[i]->name, "refs/heads/", 11) == 0) {
          const char *name = heads[i]->name + 11;
          const size_t need = strlen(name);
          if (collected + (collected > 0 ? 1 : 0) + need < out_size) {
            if (collected > 0) {
              out_branches[collected] = ',';
              collected++;
            }
            memcpy(out_branches + collected, name, need + 1);
            collected += need;
          }
        }
      }
    }
    result = exists ? 0 : 1;
  }
  git_remote_disconnect(remote);
  git_remote_free(remote);
  return result;
}

static void execute_clone(napi_env env, void *data) {
  (void)env;
  clone_work_t *work = (clone_work_t *)data;
  if (!ensure_libgit2_initialized()) {
    work->result_code = -1;
    return;
  }

  pthread_mutex_lock(&g_clone_mutex);
  if (clone_cancel_requested()) {
    mark_clone_cancelled(work, -17);
    pthread_mutex_unlock(&g_clone_mutex);
    return;
  }
  const char *ca_file = work->ca_file != NULL
                            ? work->ca_file
                            : OPENHARMONY_SYSTEM_CA_FILE;
  if (strncmp(work->url, "https://", 8) == 0 &&
      git_libgit2_opts(GIT_OPT_SET_SSL_CERT_LOCATIONS, ca_file, NULL) < 0) {
    capture_clone_error(work, -2);
    pthread_mutex_unlock(&g_clone_mutex);
    return;
  }

  git_clone_options options;
  if (git_clone_options_init(&options, GIT_CLONE_OPTIONS_VERSION) < 0) {
    work->result_code = -4;
    pthread_mutex_unlock(&g_clone_mutex);
    return;
  }
  options.checkout_branch = work->branch;
  options.fetch_opts.callbacks.credentials = acquire_credentials;
  options.fetch_opts.callbacks.transfer_progress = report_transfer_progress;
  options.fetch_opts.callbacks.payload = work;

  char *authorization_header = NULL;
  char *authorization_headers[1];
  if (work->bearer_token != NULL) {
    const char prefix[] = "Authorization: Bearer ";
    size_t token_length = strlen(work->bearer_token);
    size_t prefix_length = sizeof(prefix) - 1;
    authorization_header = (char *)malloc(prefix_length + token_length + 1);
    if (authorization_header == NULL) {
      work->result_code = -5;
      pthread_mutex_unlock(&g_clone_mutex);
      return;
    }
    memcpy(authorization_header, prefix, prefix_length);
    memcpy(authorization_header + prefix_length, work->bearer_token, token_length + 1);
    authorization_headers[0] = authorization_header;
    options.fetch_opts.custom_headers.strings = authorization_headers;
    options.fetch_opts.custom_headers.count = 1;
  }

  // 克隆前轻量预检：在下载任何对象前确认远端存在填写的分支，
  // 避免“把整个仓库拉下来才发现分支错”。仅列引用，不下载对象。
  if (work->branch != NULL && work->branch[0] != '\0') {
    git_remote_callbacks pre_callbacks = {0};
    pre_callbacks.version = GIT_REMOTE_CALLBACKS_VERSION;
    pre_callbacks.credentials = acquire_credentials;
    pre_callbacks.transfer_progress = report_transfer_progress;
    pre_callbacks.payload = work;
    git_strarray pre_headers = { NULL, 0 };
    if (work->bearer_token != NULL) {
      pre_headers.strings = authorization_headers;
      pre_headers.count = 1;
    }
    char available[1024];
    const int branch_check =
        clone_check_remote_branch(work, &pre_callbacks, &pre_headers, available, sizeof(available));
    if (branch_check == 1) {
      char message[1200];
      const int off = snprintf(message, sizeof(message), "远端不存在分支 '%s'", work->branch);
      if (off > 0 && (size_t)off < sizeof(message) && available[0] != '\0') {
        snprintf(message + off, sizeof(message) - (size_t)off, "；可用分支：%s", available);
      }
      work->error_message = strdup(message);
      work->result_code = -16;
      free(authorization_header);
      pthread_mutex_unlock(&g_clone_mutex);
      return;
    }
    // branch_check < 0：连接/认证失败，交给下方 git_clone 产生更精确错误
  }

  git_repository *repository = NULL;
  work->result_code = git_clone(&repository, work->url, work->target_path, &options);
  if (work->result_code < 0) {
    capture_clone_error(work, work->result_code);
    if (work->cancel_aborted || clone_cancel_requested()) {
      mark_clone_cancelled(work, -17);
    }
  }
  if (repository != NULL) {
    git_repository_free(repository);
  }
  free(authorization_header);
  pthread_mutex_unlock(&g_clone_mutex);
}

static void free_clone_work(clone_work_t *work) {
  free(work->url);
  free(work->target_path);
  free(work->branch);
  free(work->username);
  free(work->password);
  free(work->bearer_token);
  free(work->ca_file);
  free(work->error_message);
  free(work);
}

static void release_progress_function(clone_work_t *work) {
  if (work->progress_function != NULL) {
    (void)napi_release_threadsafe_function(work->progress_function, napi_tsfn_release);
    work->progress_function = NULL;
  }
}

static void complete_clone(napi_env env, napi_status status, void *data) {
  clone_work_t *work = (clone_work_t *)data;
  napi_value result;
  if (status == napi_ok && work->result_code == 0 &&
      napi_create_string_utf8(env, work->target_path, NAPI_AUTO_LENGTH, &result) == napi_ok) {
    napi_resolve_deferred(env, work->deferred, result);
  } else {
    napi_value message;
    napi_value error;
    const char *detail = work->error_message != NULL ? work->error_message : "unknown error";
    char *text = format_text("libgit2 clone failed (code %d): %s",
                             status == napi_ok ? work->result_code : -3, detail);
    const char *message_text = text != NULL ? text : detail;
    if (napi_create_string_utf8(env, message_text, NAPI_AUTO_LENGTH, &message) == napi_ok &&
        napi_create_error(env, NULL, message, &error) == napi_ok) {
      napi_reject_deferred(env, work->deferred, error);
    }
    free(text);
  }
  release_progress_function(work);
  napi_delete_async_work(env, work->async_work);
  free_clone_work(work);
}

static napi_value get_version(napi_env env, napi_callback_info info) {
  (void)info;
  if (!ensure_libgit2_initialized()) {
    return throw_type_error(env, "libgit2 initialization failed");
  }
  int major = 0;
  int minor = 0;
  int revision = 0;
  git_libgit2_version(&major, &minor, &revision);
  char version[32];
  (void)snprintf(version, sizeof(version), "%d.%d.%d", major, minor, revision);
  napi_value result;
  if (napi_create_string_utf8(env, version, NAPI_AUTO_LENGTH, &result) != napi_ok) {
    return throw_type_error(env, "could not read libgit2 version");
  }
  return result;
}

static napi_value get_features(napi_env env, napi_callback_info info) {
  (void)info;
  if (!ensure_libgit2_initialized()) {
    return throw_type_error(env, "libgit2 initialization failed");
  }
  int features = git_libgit2_features();
  napi_value result;
  napi_value value;
  if (napi_create_object(env, &result) != napi_ok ||
      napi_get_boolean(env, (features & GIT_FEATURE_THREADS) != 0, &value) != napi_ok ||
      napi_set_named_property(env, result, "threads", value) != napi_ok ||
      napi_get_boolean(env, (features & GIT_FEATURE_HTTPS) != 0, &value) != napi_ok ||
      napi_set_named_property(env, result, "https", value) != napi_ok ||
      napi_get_boolean(env, (features & GIT_FEATURE_SSH) != 0, &value) != napi_ok ||
      napi_set_named_property(env, result, "ssh", value) != napi_ok) {
    return throw_type_error(env, "could not read libgit2 features");
  }
  return result;
}

static bool is_trash_path(const char *path) {
  return path != NULL &&
         (strcmp(path, ".trash") == 0 || strncmp(path, ".trash/", 7) == 0);
}

static napi_value get_repository_state(napi_env env, napi_callback_info info) {
  size_t argc = 2;
  napi_value argv[2];
  napi_valuetype type;
  size_t path_length = 0;
  char *path = NULL;
  char *push_branch = NULL;
  git_repository *repository = NULL;
  git_reference *head = NULL;
  git_status_list *status = NULL;
  napi_value result;
  napi_value branch_value;
  napi_value clean_value;
  napi_value status_count_value;
  napi_value pack_count_value;
  napi_value head_value;
  napi_value tracking_known_value;
  napi_value ahead_count_value;
  napi_value behind_count_value;
  napi_value untracked_count_value;
  napi_value changes_value;
  char pack_directory[MAX_ARGUMENT_BYTES + 32];
  size_t pack_file_count = 0;
  size_t status_count = 0;
  size_t change_index = 0;
  size_t ahead_count = 0;
  size_t behind_count = 0;
  // v2.47：未跟踪文件计数（GIT_STATUS_WT_NEW 且非回收站），供丢弃对齐确认文案展示「保留 K 个」。
  size_t untracked_count = 0;
  const char *branch = "";
  char head_text[GIT_OID_HEXSZ + 1] = "";
  git_oid head_oid;
  bool clean = false;
  bool tracking_known = false;

  if (napi_get_cb_info(env, info, &argc, argv, NULL, NULL) != napi_ok ||
      (argc != 1 && argc != 2) ||
      napi_typeof(env, argv[0], &type) != napi_ok || type != napi_string ||
      napi_get_value_string_utf8(env, argv[0], NULL, 0, &path_length) != napi_ok ||
      path_length == 0 || path_length > MAX_ARGUMENT_BYTES) {
    return throw_type_error(env, "getRepositoryState expects a repository path and optional branch");
  }

  path = (char *)malloc(path_length + 1);
  if (path == NULL ||
      napi_get_value_string_utf8(env, argv[0], path, path_length + 1, &path_length) != napi_ok ||
      path[0] != '/') {
    free(path);
    return throw_type_error(env, "repository path must be absolute");
  }

  push_branch = strdup("xt2");
  if (argc == 2) {
    size_t branch_length = 0;
    napi_valuetype branch_type;
    if (napi_typeof(env, argv[1], &branch_type) != napi_ok || branch_type != napi_string ||
        napi_get_value_string_utf8(env, argv[1], NULL, 0, &branch_length) != napi_ok ||
        branch_length == 0 || branch_length > MAX_ARGUMENT_BYTES) {
      free(path);
      free(push_branch);
      return throw_type_error(env, "push branch must be a nonempty string");
    }
    char *provided_branch = (char *)malloc(branch_length + 1);
    size_t copied_branch_length = 0;
    if (provided_branch == NULL ||
        napi_get_value_string_utf8(env, argv[1], provided_branch, branch_length + 1,
                                   &copied_branch_length) != napi_ok ||
        copied_branch_length != branch_length) {
      free(path);
      free(push_branch);
      free(provided_branch);
      return throw_type_error(env, "could not read push branch");
    }
    free(push_branch);
    push_branch = provided_branch;
  }
  if (push_branch == NULL || !is_valid_branch_name(push_branch)) {
    free(path);
    free(push_branch);
    return throw_type_error(env, "invalid push branch");
  }

  if (!ensure_libgit2_initialized()) {
    free(path);
    free(push_branch);
    return throw_type_error(env, "libgit2 initialization failed");
  }
  pthread_mutex_lock(&g_clone_mutex);
  if (git_repository_open_ext(&repository, path, GIT_REPOSITORY_OPEN_NO_SEARCH, NULL) < 0) {
    git_repository_free(repository);
    pthread_mutex_unlock(&g_clone_mutex);
    free(path);
    free(push_branch);
    return throw_git_error(env, "repository could not be opened");
  }

  if (git_repository_head(&head, repository) == 0) {
    branch = git_reference_shorthand(head);
    if (branch == NULL) {
      branch = "";
    }
  }

  git_status_options status_options;
  if (git_status_options_init(&status_options, GIT_STATUS_OPTIONS_VERSION) < 0) {
    git_repository_free(repository);
    pthread_mutex_unlock(&g_clone_mutex);
    free(path);
    free(push_branch);
    return throw_git_error(env, "repository status options failed");
  }
  status_options.show = GIT_STATUS_SHOW_INDEX_AND_WORKDIR;
  status_options.flags = GIT_STATUS_OPT_INCLUDE_UNTRACKED |
                         GIT_STATUS_OPT_RECURSE_UNTRACKED_DIRS;
  if (git_status_list_new(&status, repository, &status_options) < 0) {
    git_repository_free(repository);
    pthread_mutex_unlock(&g_clone_mutex);
    free(path);
    free(push_branch);
    return throw_git_error(env, "repository status failed");
  }
  if (napi_create_array_with_length(env, 0, &changes_value) != napi_ok) {
    git_status_list_free(status);
    git_repository_free(repository);
    pthread_mutex_unlock(&g_clone_mutex);
    free(path);
    free(push_branch);
    return throw_type_error(env, "could not read repository changes");
  }
  for (size_t i = 0; i < git_status_list_entrycount(status); i++) {
    const git_status_entry *entry = git_status_byindex(status, i);
    const char *old_path = NULL;
    const char *new_path = NULL;
    if (entry != NULL && entry->head_to_index != NULL) {
      old_path = entry->head_to_index->old_file.path;
      new_path = entry->head_to_index->new_file.path;
    }
    if (entry != NULL && entry->index_to_workdir != NULL) {
      if (old_path == NULL) old_path = entry->index_to_workdir->old_file.path;
      if (new_path == NULL) new_path = entry->index_to_workdir->new_file.path;
    }
    if (!is_trash_path(old_path) && !is_trash_path(new_path)) {
      status_count++;
      const char *change_path = new_path != NULL ? new_path : old_path;
      const git_status_t flags = entry != NULL ? entry->status : GIT_STATUS_CURRENT;
      if ((flags & GIT_STATUS_WT_NEW) != 0) {
        untracked_count++;
      }
      const char *change_kind =
          (flags & (GIT_STATUS_INDEX_NEW | GIT_STATUS_WT_NEW)) != 0 ? "A" :
          (flags & (GIT_STATUS_INDEX_DELETED | GIT_STATUS_WT_DELETED)) != 0 ? "D" : "M";
      napi_value change;
      napi_value change_path_value;
      napi_value change_kind_value;
      if (change_path != NULL &&
          (napi_create_object(env, &change) != napi_ok ||
           napi_create_string_utf8(env, change_path, NAPI_AUTO_LENGTH,
                                   &change_path_value) != napi_ok ||
           napi_set_named_property(env, change, "path", change_path_value) != napi_ok ||
           napi_create_string_utf8(env, change_kind, NAPI_AUTO_LENGTH,
                                   &change_kind_value) != napi_ok ||
           napi_set_named_property(env, change, "status", change_kind_value) != napi_ok ||
           napi_set_element(env, changes_value, (uint32_t)change_index++, change) != napi_ok)) {
        git_status_list_free(status);
        git_repository_free(repository);
        pthread_mutex_unlock(&g_clone_mutex);
        free(path);
        free(push_branch);
        return throw_type_error(env, "could not read changed file path");
      }
    }
  }
  clean = status_count == 0;

  if (git_reference_name_to_id(&head_oid, repository, "HEAD") == 0) {
    git_oid_tostr(head_text, sizeof(head_text), &head_oid);
    git_reference *remote_tracking = NULL;
    char tracking_name[MAX_ARGUMENT_BYTES + 24];
    const int tracking_name_length = snprintf(tracking_name, sizeof(tracking_name),
                                              "refs/remotes/origin/%s", push_branch);
    if (tracking_name_length >= 0 &&
        (size_t)tracking_name_length < sizeof(tracking_name) &&
        git_reference_lookup(&remote_tracking, repository, tracking_name) == 0 &&
        git_reference_target(remote_tracking) != NULL) {
      if (git_graph_ahead_behind(&ahead_count, &behind_count, repository,
                                 &head_oid, git_reference_target(remote_tracking)) == 0) {
        tracking_known = true;
      } else {
        ahead_count = 0;
        behind_count = 0;
      }
    }
    git_reference_free(remote_tracking);
  }

  const char *git_directory = git_repository_path(repository);
  if (git_directory != NULL &&
      snprintf(pack_directory, sizeof(pack_directory), "%sobjects/pack", git_directory) > 0) {
    DIR *directory = opendir(pack_directory);
    if (directory != NULL) {
      struct dirent *entry;
      while ((entry = readdir(directory)) != NULL) {
        size_t name_length = strlen(entry->d_name);
        if (name_length > 5 && strcmp(entry->d_name + name_length - 5, ".pack") == 0) {
          pack_file_count++;
        }
      }
      closedir(directory);
    }
  }

  if (napi_create_object(env, &result) != napi_ok ||
      napi_create_string_utf8(env, branch, NAPI_AUTO_LENGTH, &branch_value) != napi_ok ||
      napi_set_named_property(env, result, "branch", branch_value) != napi_ok ||
      napi_create_string_utf8(env, head_text, NAPI_AUTO_LENGTH, &head_value) != napi_ok ||
      napi_set_named_property(env, result, "head", head_value) != napi_ok ||
      napi_get_boolean(env, clean, &clean_value) != napi_ok ||
      napi_set_named_property(env, result, "clean", clean_value) != napi_ok ||
      napi_create_double(env, (double)status_count, &status_count_value) != napi_ok ||
      napi_set_named_property(env, result, "statusEntryCount", status_count_value) != napi_ok ||
      napi_create_double(env, (double)pack_file_count, &pack_count_value) != napi_ok ||
      napi_set_named_property(env, result, "packFileCount", pack_count_value) != napi_ok ||
      napi_get_boolean(env, tracking_known, &tracking_known_value) != napi_ok ||
      napi_set_named_property(env, result, "trackingKnown", tracking_known_value) != napi_ok ||
      napi_create_double(env, (double)ahead_count, &ahead_count_value) != napi_ok ||
      napi_set_named_property(env, result, "aheadCount", ahead_count_value) != napi_ok ||
      napi_create_double(env, (double)behind_count, &behind_count_value) != napi_ok ||
      napi_set_named_property(env, result, "behindCount", behind_count_value) != napi_ok ||
      napi_create_double(env, (double)untracked_count, &untracked_count_value) != napi_ok ||
      napi_set_named_property(env, result, "untrackedCount", untracked_count_value) != napi_ok ||
      napi_set_named_property(env, result, "changes", changes_value) != napi_ok) {
    git_status_list_free(status);
    git_reference_free(head);
    git_repository_free(repository);
    pthread_mutex_unlock(&g_clone_mutex);
    free(path);
    free(push_branch);
    return throw_type_error(env, "could not read repository state");
  }

  git_status_list_free(status);
  git_reference_free(head);
  git_repository_free(repository);
  pthread_mutex_unlock(&g_clone_mutex);
  free(path);
  free(push_branch);
  return result;
}


/* ---- v1.75: per-file unified diff (HEAD vs worktree incl. index) ---- */
#define YAOSHI_DIFF_DEFAULT_MAX_FILES 50
#define YAOSHI_DIFF_DEFAULT_MAX_BYTES (1024u * 1024u)
#define YAOSHI_DIFF_DEFAULT_MAX_LINES 2000

typedef struct {
  char origin;         /* GIT_DIFF_LINE_* : '+', '-', ' ' */
  int old_lineno;      /* 0 when absent */
  int new_lineno;      /* 0 when absent */
  char *text;          /* owned, NUL terminated */
} yaoshi_diff_line_t;

typedef struct {
  char *path;          /* owned */
  char status;         /* 'M' | 'A' | 'D' */
  yaoshi_diff_line_t *lines;
  size_t line_count;
  size_t line_cap;
  bool truncated;
  bool binary;         /* non-text file: keep entry but never emit line diff */
} yaoshi_diff_file_t;

typedef struct {
  yaoshi_diff_file_t *files;
  size_t file_count;
  size_t file_cap;
  size_t max_files;
  size_t max_bytes;
  size_t max_lines;
  yaoshi_diff_file_t *current;    /* file receiving lines from callbacks */
  bool oom;
} yaoshi_diff_collect_t;

static void yaoshi_diff_free_collect(yaoshi_diff_collect_t *c) {
  if (c == NULL) return;
  for (size_t i = 0; i < c->file_count; i++) {
    yaoshi_diff_file_t *f = &c->files[i];
    free(f->path);
    for (size_t j = 0; j < f->line_count; j++) free(f->lines[j].text);
    free(f->lines);
  }
  free(c->files);
}

static yaoshi_diff_file_t *yaoshi_diff_get_or_create(yaoshi_diff_collect_t *c,
                                                      const char *path, char status) {
  if (path == NULL || c == NULL || c->oom) return NULL;
  for (size_t i = 0; i < c->file_count; i++) {
    if (c->files[i].path != NULL && strcmp(c->files[i].path, path) == 0)
      return &c->files[i];
  }
  if (c->file_count >= c->max_files) return NULL;
  if (c->file_count == c->file_cap) {
    size_t cap = c->file_cap == 0 ? 8 : c->file_cap * 2;
    yaoshi_diff_file_t *grown = (yaoshi_diff_file_t *)realloc(c->files, cap * sizeof(yaoshi_diff_file_t));
    if (grown == NULL) { c->oom = true; return NULL; }
    c->files = grown; c->file_cap = cap;
  }
  yaoshi_diff_file_t *f = &c->files[c->file_count++];
  memset(f, 0, sizeof(*f));
  f->path = strdup(path);
  f->status = status;
  if (f->path == NULL) { c->oom = true; return NULL; }
  return f;
}

/* Append one diff line; content is not NUL-terminated, copy exactly content_len bytes. */
static void yaoshi_diff_push_line(yaoshi_diff_collect_t *c, yaoshi_diff_file_t *f,
                                  char origin, int old_lineno, int new_lineno,
                                  const char *content, size_t content_len) {
  if (c == NULL || f == NULL || c->oom) return;
  if (f->line_count >= c->max_lines) { f->truncated = true; return; }
  if (f->line_count == f->line_cap) {
    size_t cap = f->line_cap == 0 ? 32 : f->line_cap * 2;
    yaoshi_diff_line_t *grown = (yaoshi_diff_line_t *)realloc(f->lines, cap * sizeof(yaoshi_diff_line_t));
    if (grown == NULL) { c->oom = true; return; }
    f->lines = grown; f->line_cap = cap;
  }
  char *text = (char *)malloc(content_len + 1);
  if (text == NULL) { c->oom = true; return; }
  if (content_len > 0) memcpy(text, content, content_len);
  text[content_len] = '\0';
  yaoshi_diff_line_t *line = &f->lines[f->line_count++];
  line->origin = origin;
  line->old_lineno = old_lineno < 0 ? 0 : old_lineno;
  line->new_lineno = new_lineno < 0 ? 0 : new_lineno;
  line->text = text;
}

static int yaoshi_diff_file_cb(const git_diff_delta *delta, float progress, void *payload) {
  (void)progress;
  yaoshi_diff_collect_t *c = (yaoshi_diff_collect_t *)payload;
  if (delta == NULL || c == NULL) return 0;
  const char *path = delta->new_file.path != NULL ? delta->new_file.path : delta->old_file.path;
  char status;
  switch (delta->status) {
    case GIT_DELTA_ADDED:    status = 'A'; break;
    case GIT_DELTA_DELETED:  status = 'D'; break;
    default:                 status = 'M'; break;
  }
  c->current = yaoshi_diff_get_or_create(c, path, status);
  if (c->current != NULL &&
      (delta->flags & GIT_DIFF_FLAG_BINARY) != 0) {
    c->current->binary = true; /* binary: keep entry, no textual lines */
  }
  return 0;
}

static int yaoshi_diff_line_cb(const git_diff_delta *delta, const git_diff_hunk *hunk,
                               const git_diff_line *line, void *payload) {
  (void)delta; (void)hunk;
  yaoshi_diff_collect_t *c = (yaoshi_diff_collect_t *)payload;
  if (c == NULL || line == NULL || c->current == NULL) return 0;
  if (c->current->binary) return 0;
  char origin = line->origin;
  if (origin != GIT_DIFF_LINE_ADDITION && origin != GIT_DIFF_LINE_DELETION &&
      origin != GIT_DIFF_LINE_CONTEXT) {
    return 0; /* skip FILE / HUNK / EOFLF meta lines */
  }
  yaoshi_diff_push_line(c, c->current, origin, line->old_lineno, line->new_lineno,
                        line->content, line->content_len);
  return 0;
}

/* Read an untracked/added file from disk as a blob, emit all lines as additions. */
static void yaoshi_diff_add_whole_file(yaoshi_diff_collect_t *c, git_repository *repo,
                                       const char *path) {
  if (c == NULL || repo == NULL || path == NULL || is_trash_path(path)) return;
  yaoshi_diff_file_t *f = yaoshi_diff_get_or_create(c, path, 'A');
  if (f == NULL) return;
  git_oid oid;
  git_blob *blob = NULL;
  if (git_blob_create_from_workdir(&oid, repo, path) < 0 ||
      git_blob_lookup(&blob, repo, &oid) < 0) {
    f->truncated = true;
    git_blob_free(blob);
    return;
  }
  if (git_blob_is_binary(blob)) {
    f->binary = true;
    git_blob_free(blob);
    return;
  }
  git_object_size_t size = git_blob_rawsize(blob);
  if ((git_object_size_t)c->max_bytes < size) {
    f->truncated = true;
    git_blob_free(blob);
    return;
  }
  const char *raw = (const char *)git_blob_rawcontent(blob);
  size_t remaining = (size_t)size;
  size_t start = 0;
  int lineno = 1;
  for (size_t i = 0; i < remaining; i++) {
    if (raw[i] == '\n') {
      yaoshi_diff_push_line(c, f, GIT_DIFF_LINE_ADDITION, 0, lineno++, raw + start, i - start);
      start = i + 1;
    }
  }
  if (start < remaining)
    yaoshi_diff_push_line(c, f, GIT_DIFF_LINE_ADDITION, 0, lineno++, raw + start, remaining - start);
  git_blob_free(blob);
}

/* Free a pathspec string array copied from JS (NULL-safe). */
static void free_pathspec_strings(char **strings, size_t count) {
  if (strings == NULL) return;
  for (size_t i = 0; i < count; i++) free(strings[i]);
  free(strings);
}

static void yaoshi_diff_collect_untracked(yaoshi_diff_collect_t *c, git_repository *repo,
                                          char **pathspec_strings, size_t pathspec_count) {
  git_status_options opts;
  git_status_list *status = NULL;
  if (git_status_options_init(&opts, GIT_STATUS_OPTIONS_VERSION) < 0) return;
  opts.show = GIT_STATUS_SHOW_WORKDIR_ONLY;
  opts.flags = GIT_STATUS_OPT_INCLUDE_UNTRACKED | GIT_STATUS_OPT_RECURSE_UNTRACKED_DIRS;
  /* 按需单文件取数时，untracked 扫描同样用 pathspec 过滤，避免全仓扫描。 */
  opts.pathspec.strings = pathspec_strings;
  opts.pathspec.count = pathspec_count;
  if (git_status_list_new(&status, repo, &opts) < 0) { git_status_list_free(status); return; }
  for (size_t i = 0; i < git_status_list_entrycount(status); i++) {
    const git_status_entry *e = git_status_byindex(status, i);
    if (e == NULL || e->index_to_workdir == NULL) continue;
    if ((e->status & GIT_STATUS_WT_NEW) == 0) continue;
    const char *path = e->index_to_workdir->new_file.path;
    /* 二进制未跟踪文件也要保留条目：由 add_whole_file 读 blob 判二进制后只标 binary。 */
    if (path != NULL) yaoshi_diff_add_whole_file(c, repo, path);
  }
  git_status_list_free(status);
}

static napi_value get_file_diffs(napi_env env, napi_callback_info info) {
  size_t argc = 2;
  napi_value argv[2];
  napi_valuetype type;
  size_t path_length = 0;
  char *path = NULL;
  char **pathspec_strings = NULL;
  size_t pathspec_count = 0;
  git_repository *repository = NULL;
  git_reference *head = NULL;
  git_commit *commit = NULL;
  git_tree *tree = NULL;
  git_diff *diff = NULL;
  yaoshi_diff_collect_t collect;
  memset(&collect, 0, sizeof(collect));
  collect.max_files = YAOSHI_DIFF_DEFAULT_MAX_FILES;
  collect.max_bytes = YAOSHI_DIFF_DEFAULT_MAX_BYTES;
  collect.max_lines = YAOSHI_DIFF_DEFAULT_MAX_LINES;

  if (napi_get_cb_info(env, info, &argc, argv, NULL, NULL) != napi_ok || argc < 1 ||
      napi_typeof(env, argv[0], &type) != napi_ok || type != napi_string ||
      napi_get_value_string_utf8(env, argv[0], NULL, 0, &path_length) != napi_ok ||
      path_length == 0 || path_length > MAX_ARGUMENT_BYTES) {
    return throw_type_error(env, "getFileDiffs expects an absolute repository path");
  }
  path = (char *)malloc(path_length + 1);
  if (path == NULL ||
      napi_get_value_string_utf8(env, argv[0], path, path_length + 1, &path_length) != napi_ok ||
      path[0] != '/') {
    free(path);
    return throw_type_error(env, "repository path must be absolute");
  }

  /* optional options: { maxFiles, maxBytes, maxLines, paths } */
  if (argc >= 2) {
    napi_valuetype opt_type;
    if (napi_typeof(env, argv[1], &opt_type) == napi_ok && opt_type == napi_object) {
      napi_value v;
      double d;
      if (napi_get_named_property(env, argv[1], "maxFiles", &v) == napi_ok &&
          napi_get_value_double(env, v, &d) == napi_ok && d >= 1 && d <= 1000)
        collect.max_files = (size_t)d;
      if (napi_get_named_property(env, argv[1], "maxBytes", &v) == napi_ok &&
          napi_get_value_double(env, v, &d) == napi_ok && d >= 1024 && d <= 64u * 1024u * 1024u)
        collect.max_bytes = (size_t)d;
      if (napi_get_named_property(env, argv[1], "maxLines", &v) == napi_ok &&
          napi_get_value_double(env, v, &d) == napi_ok && d >= 1 && d <= 20000)
        collect.max_lines = (size_t)d;
      /* paths: 按需只取指定文件的差异（git pathspec），避免每次点选都全仓重算。 */
      napi_value paths_value;
      bool paths_is_array = false;
      if (napi_get_named_property(env, argv[1], "paths", &paths_value) == napi_ok &&
          napi_is_array(env, paths_value, &paths_is_array) == napi_ok && paths_is_array) {
        uint32_t paths_length = 0;
        if (napi_get_array_length(env, paths_value, &paths_length) == napi_ok &&
            paths_length > 0 && paths_length <= 64) {
          pathspec_strings = (char **)calloc((size_t)paths_length, sizeof(char *));
          if (pathspec_strings == NULL) {
            free(path);
            return throw_type_error(env, "could not allocate diff pathspec");
          }
          for (uint32_t i = 0; i < paths_length; i++) {
            napi_value item;
            napi_valuetype item_type;
            size_t item_length = 0;
            if (napi_get_element(env, paths_value, i, &item) != napi_ok ||
                napi_typeof(env, item, &item_type) != napi_ok || item_type != napi_string ||
                napi_get_value_string_utf8(env, item, NULL, 0, &item_length) != napi_ok ||
                item_length == 0 || item_length > MAX_ARGUMENT_BYTES) {
              free_pathspec_strings(pathspec_strings, pathspec_count);
              pathspec_strings = NULL;
              free(path);
              return throw_type_error(env, "diff pathspec entries must be non-empty strings");
            }
            pathspec_strings[pathspec_count] = (char *)malloc(item_length + 1);
            if (pathspec_strings[pathspec_count] == NULL ||
                napi_get_value_string_utf8(env, item, pathspec_strings[pathspec_count],
                                           item_length + 1, &item_length) != napi_ok) {
              free_pathspec_strings(pathspec_strings, pathspec_count);
              pathspec_strings = NULL;
              free(path);
              return throw_type_error(env, "could not read diff pathspec entry");
            }
            pathspec_count++;
          }
        }
      }
    }
  }

  if (!ensure_libgit2_initialized()) {
    free_pathspec_strings(pathspec_strings, pathspec_count);
    free(path);
    return throw_type_error(env, "libgit2 initialization failed");
  }
  pthread_mutex_lock(&g_clone_mutex);
  if (git_repository_open_ext(&repository, path, GIT_REPOSITORY_OPEN_NO_SEARCH, NULL) < 0) {
    git_repository_free(repository);
    pthread_mutex_unlock(&g_clone_mutex);
    free_pathspec_strings(pathspec_strings, pathspec_count);
    free(path);
    return throw_git_error(env, "repository could not be opened");
  }

  /* HEAD tree (NULL for unborn HEAD -> diff against empty tree). */
  if (git_repository_head(&head, repository) == 0 &&
      git_reference_target(head) != NULL &&
      git_commit_lookup(&commit, repository, git_reference_target(head)) == 0 &&
      git_commit_tree(&tree, commit) == 0) {
    /* tree ready */
  }
  git_diff_options diff_opts;
  if (git_diff_options_init(&diff_opts, GIT_DIFF_OPTIONS_VERSION) < 0) {
    git_diff_free(diff);
    git_tree_free(tree);
    git_commit_free(commit);
    git_reference_free(head);
    git_repository_free(repository);
    pthread_mutex_unlock(&g_clone_mutex);
    free_pathspec_strings(pathspec_strings, pathspec_count);
    free(path);
    return throw_git_error(env, "could not initialize diff options");
  }
  diff_opts.pathspec.strings = pathspec_strings;
  diff_opts.pathspec.count = pathspec_count;
  if (git_diff_tree_to_workdir_with_index(&diff, repository, tree, &diff_opts) < 0) {
    git_diff_free(diff);
    git_tree_free(tree);
    git_commit_free(commit);
    git_reference_free(head);
    git_repository_free(repository);
    pthread_mutex_unlock(&g_clone_mutex);
    free_pathspec_strings(pathspec_strings, pathspec_count);
    free(path);
    return throw_git_error(env, "could not compute worktree diff");
  }
  if (git_diff_foreach(diff, yaoshi_diff_file_cb, NULL, NULL, yaoshi_diff_line_cb, &collect) != 0) {
    git_diff_free(diff);
    yaoshi_diff_free_collect(&collect);
    git_tree_free(tree); git_commit_free(commit); git_reference_free(head);
    git_repository_free(repository);
    pthread_mutex_unlock(&g_clone_mutex);
    free_pathspec_strings(pathspec_strings, pathspec_count);
    free(path);
    return throw_git_error(env, "could not read diff lines");
  }
  /* Untracked files are not in the tree diff; append them as all-addition. */
  yaoshi_diff_collect_untracked(&collect, repository, pathspec_strings, pathspec_count);
  /* Drop files that ended with no lines (e.g. mode-only change) to keep UI clean,
     but keep binary / truncated markers. */
  {
    size_t w = 0;
    for (size_t i = 0; i < collect.file_count; i++) {
      yaoshi_diff_file_t *f = &collect.files[i];
      if (f->line_count == 0 && !f->truncated && !f->binary) {
        free(f->path);
        for (size_t j = 0; j < f->line_count; j++) free(f->lines[j].text);
        free(f->lines);
        continue;
      }
      collect.files[w++] = *f;
    }
    collect.file_count = w;
  }

  napi_value result, files_arr, value, file_obj, lines_arr, line_obj, tmp;
  size_t truncated_files = 0;
  if (napi_create_object(env, &result) != napi_ok ||
      napi_create_array_with_length(env, collect.file_count, &files_arr) != napi_ok) {
    goto build_fail;
  }
  for (size_t i = 0; i < collect.file_count; i++) {
    yaoshi_diff_file_t *f = &collect.files[i];
    if (f->truncated) truncated_files++;
    if (napi_create_object(env, &file_obj) != napi_ok ||
        napi_create_string_utf8(env, f->path, NAPI_AUTO_LENGTH, &tmp) != napi_ok ||
        napi_set_named_property(env, file_obj, "path", tmp) != napi_ok ||
        napi_create_string_utf8(env, &f->status, 1, &tmp) != napi_ok ||
        napi_set_named_property(env, file_obj, "status", tmp) != napi_ok ||
        napi_create_array_with_length(env, f->line_count, &lines_arr) != napi_ok ||
        napi_set_named_property(env, file_obj, "lines", lines_arr) != napi_ok ||
        napi_get_boolean(env, f->truncated, &value) != napi_ok ||
        napi_set_named_property(env, file_obj, "truncated", value) != napi_ok ||
        napi_get_boolean(env, f->binary, &value) != napi_ok ||
        napi_set_named_property(env, file_obj, "binary", value) != napi_ok) {
      goto build_fail;
    }
    for (size_t j = 0; j < f->line_count; j++) {
      yaoshi_diff_line_t *ln = &f->lines[j];
      if (napi_create_object(env, &line_obj) != napi_ok ||
          napi_create_string_utf8(env, &ln->origin, 1, &tmp) != napi_ok ||
          napi_set_named_property(env, line_obj, "origin", tmp) != napi_ok ||
          napi_create_int32(env, ln->old_lineno, &value) != napi_ok ||
          napi_set_named_property(env, line_obj, "oldLine", value) != napi_ok ||
          napi_create_int32(env, ln->new_lineno, &value) != napi_ok ||
          napi_set_named_property(env, line_obj, "newLine", value) != napi_ok ||
          napi_create_string_utf8(env, ln->text, NAPI_AUTO_LENGTH, &tmp) != napi_ok ||
          napi_set_named_property(env, line_obj, "text", tmp) != napi_ok ||
          napi_set_element(env, lines_arr, (uint32_t)j, line_obj) != napi_ok) {
        goto build_fail;
      }
    }
    if (napi_set_element(env, files_arr, (uint32_t)i, file_obj) != napi_ok) goto build_fail;
  }
  if (napi_set_named_property(env, result, "files", files_arr) != napi_ok ||
      napi_create_double(env, (double)truncated_files, &value) != napi_ok ||
      napi_set_named_property(env, result, "truncatedFiles", value) != napi_ok) {
    goto build_fail;
  }

  git_diff_free(diff);
  yaoshi_diff_free_collect(&collect);
  git_tree_free(tree); git_commit_free(commit); git_reference_free(head);
  git_repository_free(repository);
  pthread_mutex_unlock(&g_clone_mutex);
  free_pathspec_strings(pathspec_strings, pathspec_count);
  free(path);
  return result;

build_fail:
  git_diff_free(diff);
  yaoshi_diff_free_collect(&collect);
  git_tree_free(tree); git_commit_free(commit); git_reference_free(head);
  git_repository_free(repository);
  pthread_mutex_unlock(&g_clone_mutex);
  free_pathspec_strings(pathspec_strings, pathspec_count);
  free(path);
  return throw_type_error(env, "could not build diff result");
}

static napi_value cancel_clone(napi_env env, napi_callback_info info) {
  (void)info;
  request_clone_cancel();
  napi_value undefined;
  if (napi_get_undefined(env, &undefined) != napi_ok) {
    return NULL;
  }
  return undefined;
}

static napi_value cancel_pull(napi_env env, napi_callback_info info) {
  (void)info;
  request_pull_cancel();
  napi_value undefined;
  if (napi_get_undefined(env, &undefined) != napi_ok) {
    return NULL;
  }
  return undefined;
}

static napi_value clone_async(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value argv[1];
  napi_value resource_name;
  napi_value promise;
  napi_value progress_callback = NULL;
  clone_work_t *work;
  bool progress_enabled = false;
  bool has_progress_callback = false;
  property_status_t url_status;
  property_status_t target_status;
  property_status_t branch_status;
  property_status_t username_status;
  property_status_t password_status;
  property_status_t bearer_status;
  property_status_t ca_status;

  if (napi_get_cb_info(env, info, &argc, argv, NULL, NULL) != napi_ok || argc != 1) {
    return throw_type_error(env, "clone expects one options object");
  }
  napi_valuetype options_type;
  if (napi_typeof(env, argv[0], &options_type) != napi_ok || options_type != napi_object) {
    return throw_type_error(env, "clone options must be an object");
  }

  work = (clone_work_t *)calloc(1, sizeof(*work));
  if (work == NULL) {
    return throw_type_error(env, "could not allocate clone request");
  }
  work->env = env;
  url_status = read_string_property(env, argv[0], "url", &work->url);
  target_status = read_string_property(env, argv[0], "targetPath", &work->target_path);
  branch_status = read_string_property(env, argv[0], "branch", &work->branch);
  username_status = read_string_property(env, argv[0], "username", &work->username);
  password_status = read_string_property(env, argv[0], "password", &work->password);
  bearer_status = read_string_property(env, argv[0], "bearerToken", &work->bearer_token);
  ca_status = read_string_property(env, argv[0], "caFile", &work->ca_file);
  if (napi_has_named_property(env, argv[0], "onProgress", &has_progress_callback) != napi_ok) {
    free_clone_work(work);
    return throw_type_error(env, "could not read onProgress callback");
  }
  if (has_progress_callback) {
    napi_valuetype progress_type;
    if (napi_get_named_property(env, argv[0], "onProgress", &progress_callback) != napi_ok ||
        napi_typeof(env, progress_callback, &progress_type) != napi_ok ||
        (progress_type != napi_undefined && progress_type != napi_function)) {
      free_clone_work(work);
      return throw_type_error(env, "onProgress must be a function");
    }
    progress_enabled = progress_type == napi_function;
  }

  if (url_status == PROPERTY_READ_ERROR || target_status == PROPERTY_READ_ERROR ||
      branch_status == PROPERTY_READ_ERROR || username_status == PROPERTY_READ_ERROR ||
      password_status == PROPERTY_READ_ERROR || bearer_status == PROPERTY_READ_ERROR ||
      ca_status == PROPERTY_READ_ERROR) {
    free_clone_work(work);
    return throw_type_error(env, "clone option values must be strings no longer than 8192 bytes");
  }
  if (url_status != PROPERTY_PRESENT || target_status != PROPERTY_PRESENT ||
      (branch_status == PROPERTY_PRESENT && work->branch[0] == '\0') ||
      (username_status == PROPERTY_PRESENT) != (password_status == PROPERTY_PRESENT) ||
      (username_status == PROPERTY_PRESENT &&
       (work->username[0] == '\0' || work->password[0] == '\0')) ||
      (bearer_status == PROPERTY_PRESENT &&
       (work->bearer_token[0] == '\0' || username_status == PROPERTY_PRESENT))) {
    free_clone_work(work);
    return throw_type_error(env, "clone options require url and targetPath; credentials must be paired");
  }
  if (strncmp(work->url, "https://", 8) != 0 && strncmp(work->url, "http://", 7) != 0) {
    free_clone_work(work);
    return throw_type_error(env, "only HTTP and HTTPS remotes are supported");
  }
  if (url_has_embedded_credentials(work->url)) {
    free_clone_work(work);
    return throw_type_error(env, "credentials must be passed separately from the remote URL");
  }
  if (work->target_path[0] != '/' || has_parent_segment(work->target_path)) {
    free_clone_work(work);
    return throw_type_error(env, "targetPath must be an absolute path without '..'");
  }
  if (strncmp(work->url, "https://", 8) == 0 && ca_status == PROPERTY_PRESENT &&
      (work->ca_file[0] != '/' || access(work->ca_file, R_OK) != 0)) {
    free_clone_work(work);
    return throw_type_error(env, "caFile override must be an absolute readable path");
  }
  struct stat target_stat;
  if (lstat(work->target_path, &target_stat) == 0) {
    free_clone_work(work);
    return throw_type_error(env, "targetPath must not already exist");
  }
  if (errno != ENOENT) {
    free_clone_work(work);
    return throw_type_error(env, "could not inspect targetPath");
  }

  if (napi_create_promise(env, &work->deferred, &promise) != napi_ok ||
      napi_create_string_utf8(env, "libgit2.clone", NAPI_AUTO_LENGTH, &resource_name) != napi_ok) {
    free_clone_work(work);
    return throw_type_error(env, "could not create async clone work");
  }
  if (progress_enabled &&
      napi_create_threadsafe_function(env, progress_callback, NULL, resource_name,
                                      32, 1, NULL, NULL, NULL,
                                      call_progress_on_js_thread,
                                      &work->progress_function) != napi_ok) {
    free_clone_work(work);
    return throw_type_error(env, "could not create progress callback");
  }
  if (napi_create_async_work(env, NULL, resource_name, execute_clone, complete_clone,
                             work, &work->async_work) != napi_ok) {
    release_progress_function(work);
    free_clone_work(work);
    return throw_type_error(env, "could not create async clone work");
  }
  // 新 clone 排队前复位取消标志：上一次导入遗留的陈旧取消请求不得影响本次。
  clear_clone_cancel();
  if (napi_queue_async_work(env, work->async_work) != napi_ok) {
    napi_delete_async_work(env, work->async_work);
    release_progress_function(work);
    free_clone_work(work);
    return throw_type_error(env, "could not queue async clone work");
  }
  return promise;
}

static napi_value register_module(napi_env env, napi_value exports) {
  napi_property_descriptor properties[] = {
      {"getVersion", NULL, get_version, NULL, NULL, NULL, napi_default, NULL},
      {"getFeatures", NULL, get_features, NULL, NULL, NULL, napi_default, NULL},
      {"getRepositoryState", NULL, get_repository_state, NULL, NULL, NULL, napi_default, NULL},
      {"getFileDiffs", NULL, get_file_diffs, NULL, NULL, NULL, napi_default, NULL},
      {"clone", NULL, clone_async, NULL, NULL, NULL, napi_default, NULL},
      {"cancelClone", NULL, cancel_clone, NULL, NULL, NULL, napi_default, NULL},
      {"cancelPull", NULL, cancel_pull, NULL, NULL, NULL, napi_default, NULL},
      {"gitAction", NULL, git_action_async, NULL, NULL, NULL, napi_default, NULL},
  };
  if (napi_define_properties(env, exports,
                             sizeof(properties) / sizeof(properties[0]),
                             properties) != napi_ok) {
    return NULL;
  }
  return exports;
}

NAPI_MODULE(git2_napi, register_module)
