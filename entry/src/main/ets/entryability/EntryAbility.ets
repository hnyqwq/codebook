import { AbilityConstant, common, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    AppStorage.setOrCreate<common.UIAbilityContext>('context', this.context);
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      hilog.error(DOMAIN, 'CodeBook', 'Failed to set colorMode.');
    }
    hilog.info(DOMAIN, 'CodeBook', 'Ability onCreate');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'CodeBook', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, 'CodeBook', 'Ability onWindowStageCreate');

    try {
      const mainWindow = windowStage.getMainWindowSync();
      const updateTopAvoid = (): void => {
        const systemArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
        const cutoutArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
        const topPx = Math.max(systemArea.topRect.height, cutoutArea.topRect.height);
        AppStorage.setOrCreate<number>('topRectHeightPx', topPx);
      };
      updateTopAvoid();
      mainWindow.on('avoidAreaChange', () => {
        updateTopAvoid();
      });
    } catch (err) {
      hilog.error(DOMAIN, 'CodeBook', 'Failed to get avoid area.');
    }

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'CodeBook', 'Failed to load the content.');
        return;
      }
      hilog.info(DOMAIN, 'CodeBook', 'Succeeded in loading the content.');
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, 'CodeBook', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    AppStorage.setOrCreate<number>('appEvent', 0);
  }

  onBackground(): void {
    AppStorage.setOrCreate<number>('appEvent', 1);
  }
}
