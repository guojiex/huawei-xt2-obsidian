import test from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

// v2.20 拍照插入缺陷修复与失败反馈（XT2 真机首验暴露三缺陷）：
// ① PickerProfile 用 new 后逐属性赋值，真机系统运行时实例属性只读，抛
//   「Cannot assign to read only property」（官方开发指南用带类型对象字面量构造）；
// ② readSync 传 Uint8Array 而非 ArrayBuffer，真机 EINVAL 13900020
//   「Read failed. Invalid arraybuffer or options」；
// ③ 失败 toast 硬套 v1.34「笔记 创建失败」通用模板且 ~1.5s 闪现，用户看不出失败原因。

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..')
const source = fs.readFileSync(path.join(repoRoot, 'entry', 'src', 'main', 'ets', 'pages', 'Index.ets'), 'utf8')

// 拍照链路函数体：从「拍照插入开始」日志到函数 catch/finally 收尾（临时文件清理）。
const photoFlowStart = source.indexOf("hilog.info(DOMAIN, TAG, '拍照插入开始")
const photoFlowEnd = source.indexOf('cameraPickerBusy = false', photoFlowStart)
assert.ok(photoFlowStart > 0 && photoFlowEnd > photoFlowStart, '拍照链路源码定位失败（函数被改动？）')
const photoFlow = source.slice(photoFlowStart, photoFlowEnd)

test('v2.20 20.1: PickerProfile 用带类型对象字面量构造（真机实例属性只读，禁 new + 赋值）', () => {
  assert.ok(!photoFlow.includes('new cameraPicker.PickerProfile()'),
    '不得再用 new PickerProfile() 构造（真机赋值抛 Cannot assign to read only property）')
  assert.match(
    photoFlow,
    /const profile: cameraPicker\.PickerProfile = \{\s*cameraPosition: camera\.CameraPosition\.CAMERA_POSITION_UNSPECIFIED,\s*saveUri: fileUri\.getUriFromPath\(tempPath\)\s*\};/,
    '必须按官方开发指南形态：带类型标注的对象字面量 + saveUri')
})

test('v2.20 20.2: readSync 传 ArrayBuffer 并用返回值截取实际读取长度', () => {
  assert.ok(!/readSync\(file\.fd, bytes\)/.test(photoFlow),
    '不得把 Uint8Array 直传 readSync（真机 EINVAL 13900020）')
  assert.match(
    photoFlow,
    /const buffer: ArrayBuffer = new ArrayBuffer\(stat\.size\);\s*const read: number = fileIo\.readSync\(file\.fd, buffer\);\s*const bytes: Uint8Array = new Uint8Array\(buffer, 0, read\);/,
    '必须 new ArrayBuffer(stat.size) 传入 readSync，并用返回值截取 bytes（短读不静默产出截断字节）')
})

test('v2.20 20.3: 拍照失败 toast 直显真实原因 + code，展示 3s，不套 v1.34 通用模板', () => {
  // catch 块：hilog 诊断保留 + recordBackgroundFailure 记录保留 + 直显 toast。
  assert.match(
    photoFlow,
    /this\.recordBackgroundFailure\('note', 'create', 'unknown', 'status_unknown', 'check_status',\s*err\.code, err\.message\);/,
    '诊断记录（RecentErrorStore，v1.34 最近错误）必须保留')
  assert.match(
    photoFlow,
    /'拍照未完成：' \+ detail \+ '（code ' \+ \(err\.code \?\? -1\) \+ '）',\s*duration: 3000/,
    '失败 toast 必须携带真实 message + code，且 duration 3000（v1.36/V-01 携带底层错误先例）')
  assert.match(photoFlow, /const detail: string = err\.message && err\.message\.length > 0 \? err\.message : '未知错误';/,
    'message 为空时兜底「未知错误」')
  assert.ok(!photoFlow.includes('showFailureFeedback'),
    '拍照链路不得再走 showFailureFeedback 通用模板（「笔记 创建失败」驴唇不对马嘴）')
  // 「临时文件为空」分支同样：专用文案 + 3s。
  assert.match(
    photoFlow,
    /'拍照未完成：相机没有写入照片文件，请重试',\s*duration: 3000/,
    '临时文件为空分支须用拍照专用文案并展示 3s')
})

test('v2.20: 相册插入图片链路零改动（无 ①② 同款问题，不扩大修改）', () => {
  // 相册链路仍是 picker.PhotoViewPicker（MediaLibray 侧），不经过 cameraPicker.pick。
  assert.ok(!source.includes('new cameraPicker.PickerProfile()'),
    '全文件不得残留 new PickerProfile() 构造')
})
