/**
 * ImageReferenceCounter.ets —— 图片全库引用计数（v2.49 49.4）
 *
 * 笔记内图片「删除附件文件」前的守门：同一附件可能被本笔记多处引用，也可能被本库
 * 其它笔记引用。计数 > 1 时禁止删文件（只允许移除当前这一处 Markdown 引用），
 * 计数 = 1 才放行附件入回收站。
 *
 * 扫描口径与全仓唯一图片扫描器 `ImageReferenceScan` 完全一致（跳围栏代码块、
 * decodeURIComponent + 路径归一），本类只做跨笔记聚合，不另造解析器。
 *
 * 纯逻辑、零 @kit 依赖：给定笔记内容数组即可在 Node vm 里直接测；
 * IO 枚举（FileTree.allNotesOf + readText）留在 TrashService 的薄封装里。
 */
import { ImageReferenceScan } from './ImageReferenceScan';

/** 一篇笔记的路径与正文（计数输入，IO 层组装） */
export interface NoteImageContent {
  /** 库内相对路径，如 `notes/dir/note.md` */
  notePath: string;
  /** 笔记全文 */
  content: string;
}

export class ImageReferenceCounter {
  /**
   * 统计目标图片在给定笔记集合中被引用的**次数**（不是笔记数）：
   * 同一篇笔记多处引用按多次累计，与「移除一处后文件是否仍被引用」的判定口径一致。
   * 纯函数，不读文件、不改输入。
   */
  static countReferences(notes: NoteImageContent[], imageVaultPath: string): number {
    if (imageVaultPath.length === 0) {
      return 0;
    }
    let total: number = 0;
    for (let i = 0; i < notes.length; i++) {
      const note: NoteImageContent = notes[i];
      const noteDir: string = ImageReferenceCounter.parentDirectory(note.notePath);
      const hits = ImageReferenceScan.scan(note.content, noteDir);
      for (let j = 0; j < hits.length; j++) {
        if (hits[j].vaultPath === imageVaultPath) {
          total++;
        }
      }
    }
    return total;
  }

  /**
   * 目标图片是否仍被给定笔记集合引用（至少一处）。
   * 语义等价于计数 > 0，单独提供给只需要布尔答案的调用方，语义更直白。
   */
  static isReferenced(notes: NoteImageContent[], imageVaultPath: string): boolean {
    return ImageReferenceCounter.countReferences(notes, imageVaultPath) > 0;
  }

  /** 取库内相对路径的父目录（无父段返回 ''），与 ImageReferenceScan 的 noteDir 口径一致。 */
  static parentDirectory(notePath: string): string {
    const slash: number = notePath.lastIndexOf('/');
    return slash > 0 ? notePath.substring(0, slash) : '';
  }
}
