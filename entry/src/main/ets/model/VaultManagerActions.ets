/**
 * VaultManagerActions.ets —— v2.83 库卡片分层操作纯逻辑（零 @kit / UI / this）。
 *
 * 口径真源：docs/releases/v2.83/需求文档.md D1 / 83.1 / 83.2。
 * 卡片只留常用项（设为当前 / 分享 / 改名）+「更多」；会改变同步状态 / 存储位置或删除内容的
 * 操作收进「更多」菜单，门控表达式与原卡片操作行逐条一致。
 */
import { VaultEntry } from './Vault';

export interface VaultMenuAction {
  /** migrate | downgrade | upgrade | separator | delete */
  kind: string;
  label: string;
  id: string;
  /** default | brand | danger */
  tone: string;
}

export class VaultManagerActions {
  /** 卡片是否显示「设为当前」（当前库不显示）。 */
  static showsSetCurrent(isCurrent: boolean): boolean {
    return !isCurrent;
  }

  /** 「更多」菜单项（按顺序：迁移 → 停止同步 → 恢复同步 → 分隔 → 删除 / 解除关联）。 */
  static menuActions(v: VaultEntry, canMigrate: boolean, migrationLabel: string): VaultMenuAction[] {
    const actions: VaultMenuAction[] = [];
    if (canMigrate) {
      const migrate: VaultMenuAction = {
        kind: 'migrate',
        label: migrationLabel,
        id: 'vault-manager-migrate-' + v.id,
        tone: 'brand'
      };
      actions.push(migrate);
    }
    if (v.type === 'git' && v.rootKind !== 'external') {
      const downgrade: VaultMenuAction = {
        kind: 'downgrade',
        label: '停止同步',
        id: 'vault-manager-downgrade-' + v.id,
        tone: 'default'
      };
      actions.push(downgrade);
    }
    if (v.type === 'local' && v.remote !== undefined && v.rootKind !== 'external') {
      const upgrade: VaultMenuAction = {
        kind: 'upgrade',
        label: '恢复同步',
        id: 'vault-manager-upgrade-' + v.id,
        tone: 'default'
      };
      actions.push(upgrade);
    }
    if (actions.length > 0) {
      const separator: VaultMenuAction = { kind: 'separator', label: '', id: '', tone: '' };
      actions.push(separator);
    }
    const deleteLabel: string = v.rootKind === 'external'
      ? '解除关联' : (v.type === 'git' ? '移除' : '删除');
    const deleteAction: VaultMenuAction = {
      kind: 'delete',
      label: deleteLabel,
      id: 'vault-manager-delete-' + v.id,
      tone: v.rootKind === 'external' ? 'default' : 'danger'
    };
    actions.push(deleteAction);
    return actions;
  }
}
