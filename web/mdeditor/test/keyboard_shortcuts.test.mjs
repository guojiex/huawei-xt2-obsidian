import assert from 'node:assert/strict'
import { test } from 'node:test'
import { createMarkdownShortcutBindings } from '../src/keyboardShortcuts.ts'

function bindingsByKey(editable, recorded) {
  const bindings = createMarkdownShortcutBindings({
    isEditable: () => editable,
    format: (kind) => recorded.push(kind),
    requestSave: () => recorded.push('save')
  })
  return new Map(bindings.map((binding) => [binding.key, binding]))
}

test('v2.68 source shortcuts reuse formatting actions and report save without carrying note content', () => {
  const recorded = []
  const bindings = bindingsByKey(true, recorded)
  for (const [key, action] of [['Mod-b', 'bold'], ['Mod-i', 'italic'], ['Mod-k', 'link']]) {
    const binding = bindings.get(key)
    assert.ok(binding, `${key} binding must exist`)
    assert.equal(binding.preventDefault, true)
    assert.equal(binding.run(), true)
    assert.equal(recorded.at(-1), action)
  }
  assert.equal(bindings.get('Mod-s').run(), true)
  assert.equal(recorded.at(-1), 'save')
  assert.deepEqual(recorded, ['bold', 'italic', 'link', 'save'])
  assert.equal(bindings.has('Mod-z'), false, 'undo remains owned by CodeMirror basicSetup')
})

test('v2.68 redo has an explicit cross-platform Mod-Shift-z binding', () => {
  const binding = bindingsByKey(true, []).get('Mod-Shift-z')
  assert.ok(binding)
  assert.equal(binding.preventDefault, true)
  assert.equal(typeof binding.run, 'function')
})

test('v2.68 source shortcuts do not format, save, or redo when the editor is read-only', () => {
  const recorded = []
  const bindings = bindingsByKey(false, recorded)
  assert.equal(bindings.get('Mod-b').run(), false)
  assert.equal(bindings.get('Mod-i').run(), false)
  assert.equal(bindings.get('Mod-k').run(), false)
  assert.equal(bindings.get('Mod-s').run(), false)
  assert.equal(bindings.get('Mod-Shift-z').run({}), false)
  assert.deepEqual(recorded, [])
})
