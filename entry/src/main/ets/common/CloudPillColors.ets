/**
 * CloudPillColors.ets —— 云空间状态 pill 的语义→token 配色（v2.38 / v2.92）。
 *
 * 设计 §6：未开启灰 / 已连接·同步中蓝（brand）/ 失败红（danger）。
 * CloudSyncPage 状态卡与 VaultManagerView 云入口卡共用同一组映射，避免两份手抄。
 * 颜色只走 `$r('app.color.*')` token（硬约束 17），深色模式由资源自动切换。
 */
import { CloudPillTone } from '../model/CloudUiText';

export function cloudPillBg(tone: CloudPillTone): ResourceColor {
  if (tone === 'brand') {
    return $r('app.color.brand_bg_solid');
  }
  if (tone === 'danger') {
    return $r('app.color.danger_bg');
  }
  return $r('app.color.bg_navigation');
}

export function cloudPillFg(tone: CloudPillTone): ResourceColor {
  if (tone === 'brand') {
    return $r('app.color.brand');
  }
  if (tone === 'danger') {
    return $r('app.color.danger');
  }
  return $r('app.color.text_tertiary');
}
