import assert from 'node:assert/strict'
import fs from 'node:fs'
import vm from 'node:vm'
import { createRequire } from 'node:module'
import { test } from 'node:test'

const repoRoot = new URL('../../', import.meta.url)
const read = (path) => fs.readFileSync(new URL(path, repoRoot), 'utf8')
const require = createRequire(new URL('web/mdeditor/package.json', repoRoot))
const { transformSync } = require('esbuild')

const configSource = read('entry/src/main/ets/model/RemoteConfigClientConfig.ets')
const sdkSource = read('entry/src/main/ets/model/RemoteConfigSdk.ets')
const entryAbilitySource = read('entry/src/main/ets/entryability/EntryAbility.ets')
const entryPackage = read('entry/oh-package.json5')
const entryLock = read('entry/oh-package-lock.json5')

function loadConfigModule() {
  const code = transformSync(configSource, { loader: 'ts', format: 'cjs' }).code
  const module = { exports: {} }
  vm.runInContext(code, vm.createContext({ module, exports: module.exports }))
  return module.exports
}

test('v2.69 完整客户端配置可解析并去除首尾空白；字段名与 AGC 一致', () => {
  const { parseRemoteConfigClientConfig } = loadConfigModule()
  const input = JSON.stringify({
    productId: ' project-test ',
    appId: '\tapp-test\n',
    clientId: ' client-test ',
    apiKey: ' key-test '
  })
  assert.deepEqual(JSON.parse(JSON.stringify(parseRemoteConfigClientConfig(input))), {
    productId: 'project-test',
    appId: 'app-test',
    clientId: 'client-test',
    apiKey: 'key-test'
  })
})

test('v2.69 空、坏 JSON、非对象、缺字段、空字段或非字符串配置一律不初始化', () => {
  const { parseRemoteConfigClientConfig } = loadConfigModule()
  const valid = { productId: 'project-test', appId: 'app-test', clientId: 'client-test', apiKey: 'key-test' }
  const inputs = [
    '',
    'not json',
    '[]',
    'null',
    '"text"',
    '{}',
    JSON.stringify({ ...valid, productId: '' }),
    JSON.stringify({ ...valid, appId: ' \n\t ' }),
    JSON.stringify({ ...valid, clientId: null }),
    JSON.stringify({ ...valid, apiKey: 123 }),
    JSON.stringify(Object.fromEntries(Object.entries(valid).filter(([key]) => key !== 'apiKey')))
  ]
  for (const input of inputs) {
    assert.equal(parseRemoteConfigClientConfig(input), null, `应拒绝：${input}`)
  }
})

test('v2.69 entry 固定官方 SDK 版本，锁文件记录官方包和完整性值', () => {
  assert.match(entryPackage, /"@hw-agconnect\/remote-config"\s*:\s*"1\.0\.1"/)
  assert.match(entryLock, /"@hw-agconnect\/remote-config@1\.0\.1"\s*:\s*\{/)
  assert.match(entryLock, /"version"\s*:\s*"1\.0\.1"/)
  assert.match(entryLock, /"integrity"\s*:\s*"sha512-7Fny2Ascq23d95pugKEpmzDnrs2oTQfzlHHME4qU4mmF0n26K4sw3m\/u4EzyP5uCeTVVvd4xz1sz29pxcBrV8Q=="/)
  assert.match(entryLock, /https:\/\/ohpm\.openharmony\.cn\/ohpm\/@hw-agconnect\/remote-config\/-\/remote-config-1\.0\.1\.har/)
})

test('v2.69 启动接线仅在配置齐全后调用一次 initialize，不调用任何配置消费接口', () => {
  const entryCalls = sdkSource.match(/RemoteConfig\.initialize\(options\)/g) || []
  assert.equal(entryCalls.length, 1)
  const remoteConfigMembers = [...sdkSource.matchAll(/RemoteConfig\.([A-Za-z_$][\w$]*)/g)].map((match) => match[1])
  assert.deepEqual(remoteConfigMembers, ['initialize'])
  assert.doesNotMatch(sdkSource, /\.remoteConfig\(|getMergedAll\(|loadLastFetched\(|applyDefault\(|getValue\(|fetchDiscrete\(/)
  const readAt = sdkSource.indexOf('getRawFileContentSync(REMOTE_CONFIG_CLIENT_CONFIG_FILE)')
  const parseAt = sdkSource.indexOf('parseRemoteConfigClientConfig(raw)')
  const initAt = sdkSource.indexOf('RemoteConfig.initialize(options)')
  assert.ok(readAt >= 0 && parseAt > readAt && initAt > parseAt)
  assert.match(sdkSource, /if \(config === null\)[\s\S]*?return false;[\s\S]*?const options: RemoteConfigOptions =/)
  assert.match(sdkSource, /import RemoteConfig, \{ RemoteConfigOptions \} from '@hw-agconnect\/remote-config'/)
  assert.match(sdkSource, /productId: config\.productId,[\s\S]*?appId: config\.appId,[\s\S]*?clientId: config\.clientId,[\s\S]*?apiKey: config\.apiKey/)
})

test('v2.69 EntryAbility.onCreate 调用接入入口一次；真实配置文件被忽略，样例不含凭据', () => {
  assert.match(entryAbilitySource, /import \{ initializeRemoteConfigSdk \} from '\.\.\/model\/RemoteConfigSdk'/)
  const allCalls = entryAbilitySource.match(/initializeRemoteConfigSdk\(this\.context\)/g) || []
  assert.equal(allCalls.length, 1)
  const onCreate = entryAbilitySource.slice(entryAbilitySource.indexOf('onCreate(want: Want'))
  assert.ok(onCreate.indexOf('initializeRemoteConfigSdk(this.context)') < onCreate.indexOf('this.debugLaunchWant = want'))

  const ignore = read('entry/.gitignore')
  assert.ok(ignore.split(/\r?\n/).includes('/src/main/resources/rawfile/agc_remote_config.json'))
  const sample = JSON.parse(read('entry/src/main/resources/rawfile/agc_remote_config.example.json'))
  assert.deepEqual(sample, { productId: '', appId: '', clientId: '', apiKey: '' })
  assert.equal(fs.existsSync(new URL('entry/src/main/resources/rawfile/agc_remote_config.json', repoRoot)), false)
})
