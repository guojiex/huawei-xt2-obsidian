const BRAND_TEXT = '曜石笔记'
const SEPARATOR = ' · '
const SIGNATURE_MAX_LENGTH = 20

export function shareWatermarkText(options) {
  const settings = options && typeof options === 'object' ? options : {}
  if (settings.enabled === false) {
    return ''
  }
  const raw = typeof settings.signature === 'string' ? settings.signature : ''
  const sanitized = raw.replace(/[\r\n\t]+/g, ' ').replace(/[\u0000-\u001f\u007f-\u009f]/g, '')
  const signature = Array.from(sanitized.trim()).slice(0, SIGNATURE_MAX_LENGTH).join('')
  return signature ? `${signature}${SEPARATOR}${BRAND_TEXT}` : BRAND_TEXT
}

export function appendShareWatermark(content, documentRef, options) {
  const body = content.querySelector('.preview-body')
  if (!body) {
    throw new Error('分享预览内容不可用，无法添加水印')
  }
  const existing = body.querySelector('.share-watermark')
  const text = shareWatermarkText(options)
  if (!text) {
    if (existing) {
      existing.remove()
    }
    return false
  }
  if (existing) {
    // 同一捕获 Web 连续分享时复用既有水印；顺手清掉可能残留的内联样式，
    // 恢复流内默认样式（长图分享的水印仍为流内 footer），并同步当前署名文本。
    existing.removeAttribute('style')
    if (existing.textContent !== text) {
      existing.textContent = text
    }
    return false
  }
  const watermark = documentRef.createElement('footer')
  watermark.className = 'share-watermark'
  watermark.textContent = text
  body.appendChild(watermark)
  return true
}
