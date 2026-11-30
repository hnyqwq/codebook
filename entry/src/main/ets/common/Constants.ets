export class Constants {
  static readonly TAG: string = 'CodeBook';

  // 去重参数：位置网格量化尺寸（px）、TTL 窗口（ms）、去重 Map 最大容量
  static readonly DEDUP_GRID_SIZE_PX: number = 50;
  static readonly DEDUP_TTL_MS: number = 3000;
  static readonly DEDUP_MAX_ENTRIES: number = 200;

  // 预览流尺寸（vp），与 XComponent 保持一致
  static readonly CAMERA_WIDTH_VP: number = 360;
  static readonly CAMERA_HEIGHT_VP: number = 420;

  // 相册识码单次选择张数
  static readonly ALBUM_PICK_MAX: number = 1;

  // 安全控件图库面板高度（vp）
  static readonly ALBUM_PICKER_HEIGHT_VP: number = 300;

  // 页面顶部除状态栏外的标题栏预留高度（vp）
  static readonly TITLE_BAR_CLEARANCE_VP: number = 64;

  // 页面底部为悬浮 Tab 栏预留的净空高度（vp）
  static readonly TAB_BAR_CLEARANCE_VP: number = 96;
}
