// 代码重构分析 2.2（2026-12-04）：BasePreferenceStore 测试加载助手。
// 偏好 Store 改为 extends BasePreferenceStore 后，所有 vm 切片加载它们的测试都必须
// 先把基类源码拼进 transform 输入 / vm 上下文。统一在这里读基类源码并剥掉 import。
import { createRequire } from 'node:module';
import { readSourceFile } from './source.mjs';

const require = createRequire(new URL('../../../web/mdpreview/package.json', import.meta.url));
require('esbuild');

/** 基类源码文本（已剥 import 与 export 前缀），供各测试与子类切片一起 transform。 */
export const basePreferenceStoreSource = readSourceFile(new URL(
  '../../../entry/src/main/ets/model/BasePreferenceStore.ets', import.meta.url))
  .replace(/^import .*;\n/gm, '')
  .replace(/^export /gm, '');

/** vm 上下文里基类 hilog.error 用的桩。 */
export const hilogStub = { error() {}, warn() {}, info() {}, debug() {} };
