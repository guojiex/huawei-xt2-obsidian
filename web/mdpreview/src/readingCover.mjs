/**
 * v2.114 遮住再看 Web 侧纯逻辑：
 * 与 entry/src/main/ets/model/ReadingCoverLogic.ets 同口径（源级契约测试比对）。
 */

const COVERABLE_TAGS = ['STRONG', 'B', 'MARK']

export function isCoverableElementTag(tag) {
  return COVERABLE_TAGS.includes(String(tag ?? '').toUpperCase())
}

export function readingCoverAria(hidden) {
  return hidden ? '已遮住，点按显示' : '已显示，点按遮住'
}

/** 复制选区过滤：hidden=true 的片段静默跳过，不进剪贴板。 */
export function filterCoveredSegments(segments) {
  let result = ''
  for (const segment of segments) {
    if (!segment.hidden) result += segment.text
  }
  return result
}

/**
 * 按 DOM 选区范围拆分文本片段，标记落在未揭开遮挡元素内的部分。
 * 仅处理 Text 节点，保留节点原有先后顺序。
 */
export function selectionSegments(range, hiddenPredicate) {
  if (!range || range.collapsed) return []
  const segments = []
  const parent = range.commonAncestorContainer
  const root = parent.nodeType === 1 ? parent : (parent.parentElement ?? document.body)
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT)
  let node = walker.nextNode()
  while (node !== null) {
    if (range.intersectsNode(node)) {
      const el = node.parentElement
      const from = node === range.startContainer ? range.startOffset : 0
      const to = node === range.endContainer ? range.endOffset : (node.textContent?.length ?? 0)
      const text = (node.textContent ?? '').slice(from, to)
      if (text.length > 0) {
        segments.push({ text, hidden: hiddenPredicate(el) })
      }
    }
    node = walker.nextNode()
  }
  return segments
}
