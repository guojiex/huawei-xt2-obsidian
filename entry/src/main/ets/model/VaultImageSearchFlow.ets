/**
 * VaultImageSearchFlow.ets —— 文搜图（textSearchImage）结果的库内整理流程
 * （Index.ets 服务编排层抽取，重构分析 1.4 延伸，范式对齐 VaultStatsFlow）。
 *
 * CoreVisionService 负责实际向量检索；本模块只做库内整理：
 * 命中按 relPath 去重（容忍 AQ2 未核实的重复 insert 幂等性）、限量 30、
 * 补全引用该图的笔记。外部库无索引自然返回空；检索失败由 CoreVisionService 抛出，
 * 调用方（快切面板）负责降级提示，本模块不吞错。
 */
import { textSearchImage } from '@kit.CoreVisionKit';
import { VaultAccess } from './VaultAccess';
import { VaultRegistry } from './VaultRegistry';
import { FileTree } from './FileTree';
import { NoteService } from './NoteService';
import { ImageReferenceScan } from './ImageReferenceScan';
import { CoreVisionService } from './CoreVisionService';
import { VisionImageHit } from './CoreVisionTypes';
import { parentDirectoryOf } from '../common/NotePath';

/** 单库最多回填的命中数（与迁移前 Index 内常量一致）。 */
const IMAGE_SEARCH_HIT_LIMIT: number = 30;

/**
 * 检索指定库内与 query 语义匹配的图片。
 * @param vaultId 目标库；空串或空查询直接返回空数组
 */
export async function searchVaultImages(registry: VaultRegistry,
  vaultId: string, query: string): Promise<VisionImageHit[]> {
  const trimmed: string = query.trim();
  if (vaultId.length === 0 || trimmed.length === 0) {
    return [];
  }
  const access: VaultAccess = registry.accessFor(vaultId);
  const images: textSearchImage.ImageObject[] =
    await CoreVisionService.searchImagesByText(trimmed, vaultId);
  const notes: string[] = FileTree.allNotesOf(access);
  const noteContents: string[] = [];
  const noteDirs: string[] = [];
  for (let i = 0; i < notes.length; i++) {
    noteContents.push(NoteService.tryReadNote(registry, vaultId, notes[i]) ?? '');
    noteDirs.push(parentDirectoryOf(notes[i]));
  }
  const hits: VisionImageHit[] = [];
  const seenRelPaths: string[] = [];
  const limit: number = Math.min(images.length, IMAGE_SEARCH_HIT_LIMIT);
  for (let i = 0; i < limit; i++) {
    const relPath: string | null = access.relPathForAbsolute(images[i].imagePath);
    if (relPath === null || relPath.length === 0 || seenRelPaths.indexOf(relPath) >= 0) {
      continue;
    }
    seenRelPaths.push(relPath);
    let noteRelPath: string = '';
    for (let j = 0; j < notes.length; j++) {
      if (noteContents[j].length > 0 &&
        ImageReferenceScan.isReferenced(noteContents[j], noteDirs[j], relPath)) {
        noteRelPath = notes[j];
        break;
      }
    }
    const hit: VisionImageHit = {
      imageRelPath: relPath,
      similarity: images[i].similarity,
      noteRelPath: noteRelPath
    };
    hits.push(hit);
  }
  return hits;
}
