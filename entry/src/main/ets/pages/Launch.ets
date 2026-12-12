import { common } from '@kit.AbilityKit';
import { router } from '@kit.ArkUI';
import Logger from '../common/utils/Logger';
import CommonConstants from '../common/constants/CommonConstants';

@Entry
@Component
struct LauncherPage {
  private context?: common.UIAbilityContext;

  onPageShow() {
    this.context = getContext(this) as common.UIAbilityContext;
    this.goToHome();
  }

  async goToHome() {
    router.replaceUrl({ url: CommonConstants.INDEX_PAGE_URL }).catch((error: Error) => {
      Logger.error(CommonConstants.LAUNCHER_PAGE_TAG, 'LauncherPage replaceUrl error ' + JSON.stringify(error));
    });
  }

  build() {
    Column() {
      Image($r('app.media.layered_image'))
        .width(92)
        .height(92)
        .margin({ bottom: 18 })
      Text('抠搜记账')
        .fontSize(28)
        .fontWeight(FontWeight.Bold)
        .fontColor('#111')
      Text('免登录本地记账 · AI 识票与云同步')
        .fontSize(14)
        .fontColor('#7d8985')
        .margin({ top: 8 })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#f9faf5')
  }
}
