import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'

import { mqttAuth, version } from '../lib/index.js'

const pkg = JSON.parse(
  readFileSync(new URL('../package.json', import.meta.url), 'utf8'),
)

test('mqttAuth: 不配认证时返回空对象（= 0.2.0 的纯证书行为）', () => {
  assert.deepEqual(mqttAuth({ broker: { url: 'mqtts://x:8883' } }), {})
  assert.deepEqual(mqttAuth({}), {})
  assert.deepEqual(mqttAuth(), {})
})

test('mqttAuth: username + password 原样带上，username 去首尾空白', () => {
  assert.deepEqual(
    mqttAuth({ broker: { username: ' phone-01 ', password: 'p@ss w0rd' } }),
    { username: 'phone-01', password: 'p@ss w0rd' },
  )
})

test('mqttAuth: 空串视同未配置（config.example.json 里的占位不算数）', () => {
  const example = JSON.parse(
    readFileSync(new URL('../config.example.json', import.meta.url), 'utf8'),
  )
  assert.deepEqual(mqttAuth(example), {})
  assert.deepEqual(mqttAuth({ broker: { username: '  ', password: '' } }), {})
})

test('mqttAuth: 只配 username 时只送用户名', () => {
  assert.deepEqual(
    mqttAuth({ broker: { username: 'phone-01', password: '' } }),
    { username: 'phone-01' },
  )
})

test('mqttAuth: 只配 password 时丢掉口令（匿名+口令必被拒）', () => {
  assert.deepEqual(mqttAuth({ broker: { password: 'p' } }), {})
})

test('版本号：代码里的 VERSION 与 package.json 一致', () => {
  assert.equal(version, pkg.version)
})
