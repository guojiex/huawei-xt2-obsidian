import assert from 'node:assert/strict'
import test from 'node:test'
import { appendShareWatermark } from '../src/shareWatermark.mjs'

function createElement() {
  return {
    tagName: 'footer',
    className: '',
    textContent: '',
    style: {},
    removeAttribute() {
      this.style = {}
    },
    remove() {
      this.removed = true
    }
  }
}

function captureDocument() {
  const children = []
  const body = {
    querySelector(selector) {
      return selector === '.share-watermark'
        ? children.find((child) => child.className === 'share-watermark' && !child.removed) ?? null
        : null
    },
    appendChild(child) {
      children.push(child)
    }
  }
  const content = {
    querySelector(selector) {
      return selector === '.preview-body' ? body : null
    }
  }
  const documentRef = {
    createElement(tagName) {
      const element = createElement()
      element.tagName = tagName
      return element
    }
  }
  return { body, content, children, documentRef }
}

test('appends one branded footer after the rendered note body', () => {
  const capture = captureDocument()

  assert.equal(appendShareWatermark(capture.content, capture.documentRef), true)
  assert.equal(capture.children.length, 1)
  assert.equal(capture.children[0].tagName, 'footer')
  assert.equal(capture.children[0].className, 'share-watermark')
  assert.equal(capture.children[0].textContent, '曜石笔记')
})

test('does not duplicate the watermark when capture preparation is repeated', () => {
  const capture = captureDocument()

  appendShareWatermark(capture.content, capture.documentRef)
  assert.equal(appendShareWatermark(capture.content, capture.documentRef), false)
  assert.equal(capture.children.length, 1)
})

test('reused watermark clears stale inline styles back to in-flow', () => {
  const capture = captureDocument()

  appendShareWatermark(capture.content, capture.documentRef)
  capture.children[0].style.position = 'fixed'
  assert.equal(appendShareWatermark(capture.content, capture.documentRef), false)
  assert.deepEqual(capture.children[0].style, {})
})

test('appends signature with brand and updates the same footer when signature changes', () => {
  const capture = captureDocument()

  assert.equal(appendShareWatermark(capture.content, capture.documentRef,
    { enabled: true, signature: '小林' }), true)
  assert.equal(capture.children[0].textContent, '小林 · 曜石笔记')

  assert.equal(appendShareWatermark(capture.content, capture.documentRef,
    { enabled: true, signature: '阿星' }), false)
  assert.equal(capture.children.length, 1)
  assert.equal(capture.children[0].textContent, '阿星 · 曜石笔记')
})

test('trims signature and treats whitespace-only as no signature', () => {
  const capture = captureDocument()
  appendShareWatermark(capture.content, capture.documentRef, { enabled: true, signature: '  小林  ' })
  assert.equal(capture.children[0].textContent, '小林 · 曜石笔记')

  appendShareWatermark(capture.content, capture.documentRef, { enabled: true, signature: '   ' })
  assert.equal(capture.children[0].textContent, '曜石笔记')
})

test('disabled watermark removes an existing footer and inserts nothing', () => {
  const capture = captureDocument()

  appendShareWatermark(capture.content, capture.documentRef)
  assert.equal(appendShareWatermark(capture.content, capture.documentRef,
    { enabled: false, signature: '小林' }), false)
  assert.equal(capture.children[0].removed, true)
  assert.equal(capture.children[0].textContent, '曜石笔记')

  assert.equal(appendShareWatermark(capture.content, capture.documentRef,
    { enabled: false, signature: '' }), false)
  assert.equal(capture.children.length, 1)
})

test('signature is rendered as plain text through textContent', () => {
  const capture = captureDocument()
  const signature = '  "x"<b>&\\😀  '
  appendShareWatermark(capture.content, capture.documentRef, { enabled: true, signature })
  assert.equal(capture.children[0].textContent, '"x"<b>&\\😀 · 曜石笔记')
})

test('rejects a capture document without a rendered note body', () => {
  assert.throws(
    () => appendShareWatermark({ querySelector: () => null }, { createElement() {} }),
    /分享预览内容不可用/
  )
})
