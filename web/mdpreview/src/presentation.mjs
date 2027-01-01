/** v2.86 演示状态纯逻辑：按顶层 token 分页 + 键盘映射（可在 Node 单测）。 */

export function computePresentationPages(tokenTypes) {
  const tokens = Array.isArray(tokenTypes) ? tokenTypes : []
  const pages = []
  let start = 0
  let hasH2 = false
  for (let i = 0; i < tokens.length; i++) {
    if (tokens[i] === 'h2') {
      hasH2 = true
      if (i > 0) {
        pages.push({ start, end: i - 1 })
        start = i
      }
    }
  }
  if (tokens.length === 0) {
    pages.push({ start: 0, end: -1 })
  } else {
    pages.push({ start, end: tokens.length - 1 })
  }
  return { pages, hasH2 }
}

export function presentationKeyAction(key, shiftKey = false) {
  if (key === 'ArrowRight' || key === 'ArrowDown' || key === 'PageDown' || key === ' ') {
    return shiftKey && key === ' ' ? 'prev' : 'next'
  }
  if (key === 'ArrowLeft' || key === 'ArrowUp' || key === 'PageUp') {
    return 'prev'
  }
  if (key === 'Home') return 'first'
  if (key === 'End') return 'last'
  if (key === 'Escape') return 'exit'
  return 'none'
}

export function presentationNextCommand(pageIndex, pageCount, scrollable, atBottom, atTop) {
  if (pageCount <= 0) return { action: 'none', pageIndex: 0 }
  if (scrollable && !atBottom) return { action: 'scroll', pageIndex }
  if (pageIndex < pageCount - 1) return { action: 'page', pageIndex: pageIndex + 1 }
  return { action: 'boundary', pageIndex }
}

export function presentationPrevCommand(pageIndex, pageCount) {
  if (pageCount <= 0) return { action: 'none', pageIndex: 0 }
  if (pageIndex > 0) return { action: 'page', pageIndex: pageIndex - 1 }
  return { action: 'boundary', pageIndex }
}
