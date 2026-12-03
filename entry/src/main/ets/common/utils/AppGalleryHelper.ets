import { common, Want } from '@kit.AbilityKit';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { productViewManager, updateManager } from '@kit.StoreKit';

export interface AppUpdateCheckOutcome {
  hasUpdate: boolean;
  message: string;
}

export class AppGalleryHelper {
  private static readonly BUNDLE_NAME: string = 'com.example.my_account';

  static async checkAppUpdate(context: common.UIAbilityContext, silent: boolean = false): Promise<AppUpdateCheckOutcome> {
    try {
      if (!canIUse('SystemCapability.AppGalleryService.Distribution.Update')) {
        return {
          hasUpdate: false,
          message: silent ? '' : '当前设备暂不支持应用市场自动检测更新'
        };
      }
      const checkResult = await updateManager.checkAppUpdate(context);
      if (checkResult.updateAvailable === updateManager.UpdateAvailableCode.LATER_VERSION_EXIST) {
        try {
          await updateManager.showUpdateDialog(context);
        } catch (dialogError) {
          const err = dialogError as BusinessError;
          console.warn(`[AppGalleryHelper] showUpdateDialog failed, code=${err.code}, message=${err.message}`);
        }
        return {
          hasUpdate: true,
          message: '发现新版本，已打开更新提示'
        };
      }
      return {
        hasUpdate: false,
        message: silent ? '' : '当前已是最新版本'
      };
    } catch (error) {
      const err = error as BusinessError;
      console.warn(`[AppGalleryHelper] checkAppUpdate skipped, code=${err.code}, message=${err.message}`);
      return {
        hasUpdate: false,
        message: silent ? '' : '暂未检测到新版本，可前往华为应用市场查看'
      };
    }
  }

  static openAppGalleryDetail(context: common.UIAbilityContext): boolean {
    try {
      if (!canIUse('SystemCapability.AppGalleryService.Distribution.Recommendations')) {
        return false;
      }
      const wantParam: Want = {
        parameters: {
          bundleName: AppGalleryHelper.BUNDLE_NAME
        }
      };
      productViewManager.loadProduct(context, wantParam, {
        onError: (error: BusinessError) => {
          console.warn(`[AppGalleryHelper] loadProduct error, code=${error.code}, message=${error.message}`);
        }
      });
      return true;
    } catch (error) {
      const err = error as BusinessError;
      console.warn(`[AppGalleryHelper] openAppGalleryDetail failed, code=${err.code}, message=${err.message}`);
      return false;
    }
  }

  static async copyShareInvite(inviteCode: string = ''): Promise<boolean> {
    try {
      const cleanCode = inviteCode.trim();
      const shareText = cleanCode.length > 0
        ? `推荐一款纯血鸿蒙极简无广告记账 App「抠搜记账」：拍照自动识别小票、支持 AI 消费点评！在华为应用市场搜索「抠搜记账」即可下载，我的邀请码：${cleanCode}`
        : `推荐一款纯血鸿蒙极简无广告记账 App「抠搜记账」：拍照自动识别小票、支持 AI 消费点评！在华为应用市场搜索「抠搜记账」即可免费体验。`;
      const pasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, shareText);
      const systemPasteboard = pasteboard.getSystemPasteboard();
      await systemPasteboard.setData(pasteData);
      return true;
    } catch (error) {
      const err = error as BusinessError;
      console.warn(`[AppGalleryHelper] copyShareInvite failed, code=${err.code}, message=${err.message}`);
      return false;
    }
  }
}
