export interface Git2Features {
  threads: boolean;
  https: boolean;
  ssh: boolean;
}

export interface Git2Progress {
  totalObjects: number;
  indexedObjects: number;
  receivedObjects: number;
  localObjects: number;
  totalDeltas: number;
  indexedDeltas: number;
  receivedBytes: number;
  operation?: 'fetch' | 'push';
}

export interface Git2CloneOptions {
  url: string;
  targetPath: string;
  branch?: string;
  username?: string;
  password?: string;
  bearerToken?: string;
  caFile?: string;
  onProgress?: (progress: Git2Progress) => void;
}

export interface Git2RepositoryState {
  branch: string;
  head: string;
  clean: boolean;
  statusEntryCount: number;
  packFileCount: number;
  trackingKnown: boolean;
  aheadCount: number;
  behindCount: number;
  /** v2.47：未跟踪文件数（GIT_STATUS_WT_NEW，不含回收站），丢弃对齐确认文案用。 */
  untrackedCount: number;
  changes: Git2FileChange[];
}

export interface Git2FileChange {
  path: string;
  status: 'M' | 'A' | 'D';
}

export interface Git2ActionOptions {
  operation: 'stage' | 'commit' | 'fetch' | 'push' | 'pull' | 'discardLocal' | 'reattach';
  repositoryPath: string;
  remoteUrl?: string;
  targetBranch?: string;
  username?: string;
  password?: string;
  bearerToken?: string;
  caFile?: string;
  message?: string;
  authorName?: string;
  authorEmail?: string;
  onProgress?: (progress: Git2Progress) => void;
}

export interface Git2DiffLine {
  origin: '+' | '-' | ' ';
  oldLine: number;
  newLine: number;
  text: string;
}

export interface Git2FileDiff {
  path: string;
  status: 'M' | 'A' | 'D';
  lines: Git2DiffLine[];
  truncated: boolean;
  /** 图片 / 附件等非文本文件：只保留条目，不提供逐行差异。 */
  binary: boolean;
}

export interface Git2FileDiffs {
  files: Git2FileDiff[];
  truncatedFiles: number;
}

export interface Git2DiffOptions {
  maxFiles?: number;
  maxBytes?: number;
  maxLines?: number;
  /** 只取这些路径的差异（git pathspec，须转义通配符），缺省取全部。 */
  paths?: string[];
}

declare const nativeGit2: {
  getVersion(): string;
  getFeatures(): Git2Features;
  getRepositoryState(path: string, targetBranch?: string): Git2RepositoryState;
  getFileDiffs(path: string, options?: Git2DiffOptions): Git2FileDiffs;
  clone(options: Git2CloneOptions): Promise<string>;
  cancelClone(): void;
  cancelPull(): void;
  gitAction(options: Git2ActionOptions): Promise<string>;
};

export default nativeGit2;
