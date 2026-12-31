import { Constants } from './Constants';
import { AppSettings } from './AppSettings';

/**
 * 连续扫码去重（核心能力）："内容 + 位置 + TTL" 三维联合去重。
 * - Key = originalValue + scanCodeRect 中心点网格量化结果
 * - 放行条件 = Key 未在 TTL 窗口内出现过（TTL 由设置面板"连续扫码间隔"控制）
 * - scanCodeRect 为空时降级为 纯内容 + TTL
 * - Map 容量上限保护，避免长时间连续扫码无限增长
 */
export class ScanDeduper {
  private firstSeen: Map<string, number> = new Map<string, number>();

  /**
   * @param value 码内容 originalValue
   * @param rect  码图位置（px，相对 XComponent），可能为空
   * @param now   当前时间戳
   * @returns true 表示是"新"的码，应放行
   */
  accept(value: string, rectLeft: number | undefined, rectTop: number | undefined,
    rectRight: number | undefined, rectBottom: number | undefined, now: number): boolean {
    const ttl = AppSettings.getDedupTtl();
    const grid = ScanDeduper.buildGridKey(rectLeft, rectTop, rectRight, rectBottom);
    const key = value + '|' + grid;
    const seenAt = this.firstSeen.get(key);
    if (seenAt !== undefined && now - seenAt < ttl) {
      return false;
    }
    if (this.firstSeen.size >= Constants.DEDUP_MAX_ENTRIES) {
      // 先整体做一次 TTL 清理，仍超限则清空（扫码是会话级场景，清空可接受）
      this.cleanup(now);
      if (this.firstSeen.size >= Constants.DEDUP_MAX_ENTRIES) {
        this.firstSeen.clear();
      }
    }
    this.firstSeen.set(key, now);
    return true;
  }

  /** 清理 TTL 窗口之外的记录，防止长时间连续扫码 Map 无限增长 */
  cleanup(now: number): void {
    const ttl = AppSettings.getDedupTtl();
    const keysToDelete: string[] = [];
    this.firstSeen.forEach((seenAt: number, key: string) => {
      if (now - seenAt >= ttl) {
        keysToDelete.push(key);
      }
    });
    for (const key of keysToDelete) {
      this.firstSeen.delete(key);
    }
  }

  reset(): void {
    this.firstSeen.clear();
  }

  private static buildGridKey(left: number | undefined, top: number | undefined,
    right: number | undefined, bottom: number | undefined): string {
    if (left === undefined || top === undefined || right === undefined || bottom === undefined) {
      return 'noloc';
    }
    const grid = Constants.DEDUP_GRID_SIZE_PX;
    const cx = Math.floor((left + right) / 2 / grid);
    const cy = Math.floor((top + bottom) / 2 / grid);
    return cx.toString() + '_' + cy.toString();
  }
}
