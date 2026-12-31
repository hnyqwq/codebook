import { common } from '@kit.AbilityKit';
import { LengthMetrics, SymbolGlyphModifier } from '@kit.ArkUI';
import {
  HdsNavigation,
  HdsNavigationTitleMode,
  HdsTabs,
  HdsTabsController,
  hdsMaterial,
  ScrollEffectType,
} from '@kit.UIDesignKit';
import { ScanPage } from '../components/ScanPage';
import { GeneratePage } from '../components/GeneratePage';
import { HistoryPage } from '../components/HistoryPage';
import { DocPage } from '../components/DocPage';
import { SettingsPanel } from '../components/SettingsPanel';
import { AppSettings } from '../common/AppSettings';
import { CodeDatabase } from '../db/CodeDatabase';

/**
 * 码册主框架：沉浸光感 Tab（HdsNavigation + HdsTabs）。
 * - barFloatingStyle 的 systemMaterialEffect 由设备材质检测决定降级策略
 * - titleBar 渐变模糊滚动联动，每个页面用 Scroller + bindToScrollable 绑定
 */
@Entry
@Component
struct Index {
  @State currentTab: number = 0;
  @State tabMaterialType: number = hdsMaterial.MaterialType.ADAPTIVE;
  @State tabMaterialLevel: number = hdsMaterial.MaterialLevel.SMOOTH;
  @State showSettings: boolean = false;
  @StorageProp('requestSwitchTab') @Watch('onSwitchTabRequest') requestSwitchTab: number = -1;
  private tabsController: HdsTabsController = new HdsTabsController();
  private scrollerScan: Scroller = new Scroller();
  private scrollerGenerate: Scroller = new Scroller();
  private scrollerHistory: Scroller = new Scroller();
  private scrollerDocs: Scroller = new Scroller();

  private getCurScroll(): Scroller {
    if (this.currentTab === 1) {
      return this.scrollerGenerate;
    }
    if (this.currentTab === 2) {
      return this.scrollerHistory;
    }
    if (this.currentTab === 3) {
      return this.scrollerDocs;
    }
    return this.scrollerScan;
  }

  private getMainTitle(): string {
    if (this.currentTab === 1) {
      return this.getString($r('app.string.tab_generate'));
    }
    if (this.currentTab === 2) {
      return this.getString($r('app.string.tab_history'));
    }
    if (this.currentTab === 3) {
      return this.getString($r('app.string.tab_docs'));
    }
    return this.getString($r('app.string.tab_scan'));
  }

  /** 扫码页等子页面通过 AppStorage 请求切换 Tab（-1 表示无请求） */
  onSwitchTabRequest(): void {
    if (this.requestSwitchTab >= 0) {
      this.tabsController.changeIndex(this.requestSwitchTab);
      AppStorage.setOrCreate<number>('requestSwitchTab', -1);
    }
  }

  /** Tab 栏符号图标：sys.symbol 必须经 SymbolGlyphModifier 包装才能渲染 */
  private tabBarStyle(symbol: Resource, text: Resource): BottomTabBarStyle {
    const icon: TabBarSymbol = { normal: new SymbolGlyphModifier(symbol) };
    return new BottomTabBarStyle(icon, text);
  }

  private getString(res: Resource): string {
    const context = AppStorage.get<common.UIAbilityContext>('context');
    if (context === undefined) {
      return '';
    }
    return context.resourceManager.getStringSync(res.id);
  }

  async aboutToAppear(): Promise<void> {
    AppStorage.setOrCreate<number>('currentTabIndex', 0);
    const context = AppStorage.get<common.UIAbilityContext>('context');
    if (context === undefined) {
      return;
    }
    // 设备材质检测：无 IMMERSIVE 降级 ADAPTIVE+GENTLE，检测失败兜底 SMOOTH+ADAPTIVE
    try {
      const materialTypes: Array<hdsMaterial.MaterialType> = hdsMaterial.getSystemMaterialTypes();
      const hasImmersive: boolean =
        materialTypes.some((t: hdsMaterial.MaterialType) => t === hdsMaterial.MaterialType.IMMERSIVE);
      if (materialTypes.length === 0) {
        this.tabMaterialLevel = hdsMaterial.MaterialLevel.SMOOTH;
        this.tabMaterialType = hdsMaterial.MaterialType.ADAPTIVE;
      } else if (!hasImmersive) {
        this.tabMaterialLevel = hdsMaterial.MaterialLevel.GENTLE;
        this.tabMaterialType = hdsMaterial.MaterialType.ADAPTIVE;
      } else {
        this.tabMaterialLevel = hdsMaterial.MaterialLevel.EXQUISITE;
        this.tabMaterialType = hdsMaterial.MaterialType.IMMERSIVE;
      }
    } catch (err) {
      this.tabMaterialLevel = hdsMaterial.MaterialLevel.SMOOTH;
      this.tabMaterialType = hdsMaterial.MaterialType.ADAPTIVE;
    }
    try {
      await AppSettings.init(context);
      await CodeDatabase.init(context);
    } catch (e) {
      // 数据库初始化失败时页面仍可渲染，操作时会提示错误
    }
  }

  build() {
    HdsNavigation() {
      HdsTabs({ controller: this.tabsController }) {
        TabContent() {
          ScanPage({ scroller: this.scrollerScan })
        }
        .tabBar(this.tabBarStyle($r('sys.symbol.qrcode'), $r('app.string.tab_scan')))

        TabContent() {
          GeneratePage({ scroller: this.scrollerGenerate })
        }
        .tabBar(this.tabBarStyle($r('sys.symbol.plus'), $r('app.string.tab_generate')))

        TabContent() {
          HistoryPage({ scroller: this.scrollerHistory })
        }
        .tabBar(this.tabBarStyle($r('sys.symbol.clock'), $r('app.string.tab_history')))

        TabContent() {
          DocPage({ scroller: this.scrollerDocs })
        }
        .tabBar(this.tabBarStyle($r('sys.symbol.doc_text'), $r('app.string.tab_docs')))
      }
      .barPosition(BarPosition.End)
      .vertical(false)
      .barOverlap(true)
      .scrollable(true)
      .barFloatingStyle({
        barBottomMargin: 28,
        systemMaterialEffect: {
          materialType: this.tabMaterialType,
          materialLevel: this.tabMaterialLevel,
        },
      })
      .onChange((index: number) => {
        this.currentTab = index;
        AppStorage.setOrCreate<number>('currentTabIndex', index);
      })
    }
    .titleBar({
      content: {
        title: {
          mainTitle: this.getMainTitle()
        },
        menu: {
          value: [{
            content: {
              icon: $r('sys.symbol.gearshape'),
              action: (): void => {
                this.showSettings = true;
              }
            }
          }]
        }
      },
      style: {
        scrollEffectOpts: {
          // 参考项目同款：内容滚入标题栏区域时出现渐变模糊垫底
          enableScrollEffect: true,
          scrollEffectType: ScrollEffectType.GRADIENT_BLUR,
          blurEffectiveStartOffset: LengthMetrics.vp(0),
          blurEffectiveEndOffset: LengthMetrics.vp(56),
        },
        originalStyle: {
          backgroundStyle: {
            backgroundColor: '#00ffffff'
          },
          contentStyle: {
            titleStyle: { mainTitleColor: $r('app.color.color_text_primary') },
            menuStyle: {
              iconColor: $r('app.color.color_primary')
            }
          }
        },
        scrollEffectStyle: {
          backgroundStyle: {
            backgroundColor: '#00ffffff'
          },
          contentStyle: {
            titleStyle: { mainTitleColor: $r('app.color.color_text_primary') },
            menuStyle: {
              backgroundColor: '#FFFFFF',
              iconColor: $r('app.color.color_primary')
            }
          }
        }
      }
    })
    .bindToScrollable([this.getCurScroll()])
    .mode(NavigationMode.Stack)
    .titleMode(HdsNavigationTitleMode.MINI)
    .hideBackButton(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.color_bg'))
    .bindSheet($$this.showSettings, this.settingsSheetBuilder(), {
      preferType: SheetType.BOTTOM,
      height: SheetSize.FIT_CONTENT,
      showClose: true,
      backgroundColor: $r('app.color.color_bg'),
      onWillDisappear: () => {
        this.showSettings = false;
      }
    })
  }

  @Builder
  settingsSheetBuilder() {
    SettingsPanel()
  }
}
