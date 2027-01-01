/**
 * v2.113 标题折叠 DOM 范围纯计算：
 * 输入渲染后按顺序排列的顶层单元（每个单元最多含一个标题），
 * 输出需要隐藏（fold-hidden）的单元序号。标题自身始终可见。
 *
 * 折叠范围止于下一个同级或更高级标题；嵌套折叠按栈叠加。
 */
export function foldedUnitIndices(units, foldedIndices) {
  const folded = new Set(foldedIndices)
  const stack = []
  const hidden = []
  for (const unit of units) {
    if (unit.headingLevel !== null && unit.headingLevel !== undefined) {
      while (stack.length > 0 && stack[stack.length - 1].level >= unit.headingLevel) {
        stack.pop()
      }
    }
    if (stack.length > 0) hidden.push(unit.index)
    if (unit.headingIndex !== null && unit.headingIndex !== undefined &&
      folded.has(unit.headingIndex)) {
      stack.push({ level: unit.headingLevel, index: unit.headingIndex })
    }
  }
  return hidden
}

/** 折叠按钮的读屏名与展开态，供渲染与测试共用。 */
export function headingFoldAria(folded) {
  return {
    expanded: folded ? 'false' : 'true',
    label: folded ? '展开本节' : '折叠本节'
  }
}
