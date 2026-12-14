import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'

const pkg = JSON.parse(
  readFileSync(new URL('../package.json', import.meta.url), 'utf8'),
)

test('dshGo manifest: v1 + AO strip + panel', () => {
  assert.equal(pkg.dshGo.v, 1)
  const strip = pkg.dshGo.contributes['composer.strip']
  assert.ok(Array.isArray(strip) && strip.some((x) => x.id === 'ao-status'))
  const panels = pkg.dshGo.contributes.panels
  assert.ok(Array.isArray(panels) && panels.some((x) => x.id === 'ao-jobs'))
})

test('engines: node + dsh range', () => {
  assert.match(pkg.engines.node, />=22/)
  assert.match(pkg.engines.dsh, /0\.2\.1-rc\.2/)
})
