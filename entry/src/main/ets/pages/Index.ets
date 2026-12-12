import { AppGalleryHelper } from '../common/utils/AppGalleryHelper';
import { Home } from './components/Home'
import { INIT_TAG, Money, Tag } from './components/Money';
import { MyKeyboard } from './components/MyKeyboard';
import { Settings } from './components/Settings';
import { Statistics } from './components/Statistics';
import { Wishlist } from './components/Wishlist';
import { preferences } from '@kit.ArkData';
import { promptAction, router } from '@kit.ArkUI';
import RdbUtils, { AccountRecordInput } from '../common/rdbUtils/RdbUtils';
import { BusinessError } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { OnDeviceAccountingAiService } from '../common/ai/OnDeviceAccountingAiService';
import { ReceiptOcrService } from '../common/ai/ReceiptOcrService';
import { BitstripeApiService, ReceiptRecognitionItem, ServerAccountRecord } from '../common/server/BitstripeApiService';
import CommonConstants from '../common/constants/CommonConstants';
import CustomDialogComponent from '../view/CustomDialogComponent';
import { GlobalContext } from '../common/utils/GlobalContext';
import Logger from '../common/utils/Logger';

@Entry
@Component
struct Index {
  private context?: common.UIAbilityContext;
  privacyDialogController: CustomDialogController = new CustomDialogController({
    builder: CustomDialogComponent({
      cancel: () => {
        this.onPrivacyCancel();
      },
      confirm: () => {
        this.onPrivacyConfirm();
      }
    }),
    alignment: DialogAlignment.Bottom,
    offset: { dx: 0, dy: CommonConstants.DIALOG_CONTROLLER_DY_OFFSET },
    customStyle: true,
    autoCancel: false
  });
  @State privacyAgreed: boolean = false;
  @State localRecordCount: number = 0;
  @State currentMenu: string = 'home';
  @State selectedTag: Tag | null = null;
  @State accountLabel: string = '未登录';
  @State userId: string = 'local';
  @State appToken: string = '';
  @State smartText: string = '';
  @State noteText: string = '';
  @State parsedAmount: string = '';
  @State ocrLoading: boolean = false;
  @State receiptItems: ReceiptRecognitionItem[] = [];
  private static readonly SYNC_COOLDOWN_MS: number = 10000;
  private syncInFlight: boolean = false;
  private lastSyncAttemptAt: number = 0;
  private hasCheckedAppUpdate: boolean = false;
  private updateCheckTimer: number = -1;
  @Watch('handleSyncRevisionChange') @State syncRevision: number = 0;
  @State serverHost: string = CommonConstants.BITSTRIPE_KOUSOU_DEFAULT_HOST;

  getMenuTitle(name: string) {
    if (name === 'home') {
      return '今天';
    }
    if (name === 'money') {
      return '记账';
    }
    if (name === 'statistics') {
      return '统计';
    }
    if (name === 'wishlist') {
      return '心愿';
    }
    if (name === 'settings') {
      return '设置';
    }
    return '统计';
  }

  getMenuIcon(name: string) {
    if (name === 'statistics') {
      return 'chart.svg';
    }
    if (name === 'wishlist') {
      return 'tag.svg';
    }
    if (name === 'settings') {
      return 'overview.svg';
    }
    return `${name}.svg`;
  }

  @Builder homeBuilder() {
    Column() {
      Row() {
        Text('今天')
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .width('100%')
          .height(44)
          .align(Alignment.Center)
          .textAlign(TextAlign.Center)
          .fontColor('#010101')
      }

      if (this.userId === 'local') {
        Row() {
          Text(this.localRecordCount > 0
            ? `本机已有 ${this.localRecordCount} 笔未同步 · 登录防丢失`
            : '免登录本地记账中 · 登录后云同步 & AI 识票')
            .fontSize(12)
            .fontColor('#2f524a')
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.localRecordCount > 0 ? '一键同步' : '一键登录')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#ffffff')
            .backgroundColor('#2f7468')
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .border({ radius: 12 })
            .margin({ left: 8 })
        }
        .width('92%')
        .margin({ top: 2, bottom: 6 })
        .padding({ left: 12, right: 10, top: 8, bottom: 8 })
        .backgroundColor('#e8f5ef')
        .border({ radius: 10, width: 1, color: '#b9dfd0' })
        .onClick(() => {
          this.goLogin();
        })
      }

      if (this.receiptItems.length > 0) {
        Column() {
          ForEach(this.receiptItems, (item: ReceiptRecognitionItem, index: number) => {
            Row() {
              Text(`${item.category || '日用品'} · ${item.description || '票据项目'}`)
                .fontSize(12)
                .fontColor('#34413d')
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(`¥${item.amount}`)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor('#111')
            }
            .width('100%')
            .padding({ top: 5, bottom: 5 })
          }, (item: ReceiptRecognitionItem, index: number) => `${index}_${item.description}_${item.amount}`)
          Button('全部入账')
            .fontSize(13)
            .height(34)
            .width('100%')
            .margin({ top: 6 })
            .backgroundColor('#a1e0cf')
            .fontColor('#1f2f2b')
            .onClick(() => {
              this.saveReceiptItems();
            })
        }
        .width('100%')
        .margin({ top: 4, bottom: 4 })
        .padding({ left: 14, right: 14, top: 8, bottom: 8 })
        .backgroundColor('#fff')
        .border({ radius: 8, width: 1, color: '#edf0ec' })
      }

      Home({
        currentMenu: $currentMenu,
        userId: $userId,
        syncRevision: $syncRevision,
        ocrLoading: this.ocrLoading,
        onRecognizeImage: (): void => {
          this.recognizeReceiptImage();
        }
      })
        .layoutWeight(1)
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder countBuilder() {
    Column(){
      Money({
        selectedTag: $selectedTag,
        userId: $userId,
        appToken: $appToken,
        currentMenu: $currentMenu
      })
        .layoutWeight(1)

      TextInput({ placeholder: '备注，例如：和朋友午餐、客户报销', text: this.noteText })
        .height(42)
        .fontSize(14)
        .fontColor('#111')
        .placeholderColor('#7d8985')
        .backgroundColor('#f2f5f0')
        .border({ radius: 8 })
        .margin({ left: 18, right: 18, top: 4, bottom: 4 })
        .onChange((value: string) => {
          this.noteText = value;
        })

      MyKeyboard({
        selectedTag: $selectedTag,
        parsedAmount: $parsedAmount,
        smartText: $smartText,
        noteText: $noteText,
        userId: $userId,
        appToken: $appToken,
        currentMenu: $currentMenu,
        syncRevision: $syncRevision
      })
        .height(248)
    }

  }

  @Builder statisticsBuilder() {
    Statistics({ userId: $userId, appToken: $appToken, syncRevision: $syncRevision })
  }

  @Builder wishlistBuilder() {
    Wishlist({ userId: $userId, appToken: $appToken })
  }

  @Builder settingsBuilder() {
    Settings({
      accountLabel: $accountLabel,
      userId: $userId,
      appToken: $appToken,
      serverHost: $serverHost
    })
  }

  aboutToAppear() {
    this.context = getContext(this) as common.UIAbilityContext;
  }

  aboutToDisappear() {
    if (this.updateCheckTimer !== -1) {
      clearTimeout(this.updateCheckTimer);
      this.updateCheckTimer = -1;
    }
  }

  handleSyncRevisionChange() {
    this.refreshLocalRecordCount();
  }

  async refreshLocalRecordCount() {
    this.localRecordCount = await RdbUtils.countLocalRecords();
  }

  onPrivacyCancel() {
    this.context?.terminateSelf();
  }

  onPrivacyConfirm() {
    this.privacyAgreed = true;
    preferences.getPreferences(getContext(this), CommonConstants.PREFERENCES_FILE_NAME).then((store: preferences.Preferences) => {
      store.put(CommonConstants.PREFERENCES_KEY_PRIVACY, false).then(() => {
        store.flush().then(() => {
          Logger.info(CommonConstants.LAUNCHER_PAGE_TAG, 'Privacy agreement saved on index page.');
          this.restoreSavedAuth();
          this.scheduleSilentUpdateCheck();
        }).catch((err: Error) => {
          Logger.error(CommonConstants.LAUNCHER_PAGE_TAG, 'Flush privacy agreement failed, err: ' + err);
        });
      }).catch((err: Error) => {
        Logger.error(CommonConstants.LAUNCHER_PAGE_TAG, 'Save privacy agreement failed, err: ' + err);
      });
    }).catch((err: Error) => {
      Logger.error(CommonConstants.LAUNCHER_PAGE_TAG, 'Get preferences for privacy failed, err: ' + err);
    });
  }

  async ensurePrivacyAgreement(): Promise<boolean> {
    const store = await preferences.getPreferences(getContext(this), CommonConstants.PREFERENCES_FILE_NAME);
    const needPrivacy = await store.get(CommonConstants.PREFERENCES_KEY_PRIVACY, true);
    if (needPrivacy) {
      this.privacyAgreed = false;
      GlobalContext.getContext().setObject('isJumpPrivacy', false);
      this.privacyDialogController.open();
      return false;
    }
    this.privacyAgreed = true;
    GlobalContext.getContext().setObject('isJumpPrivacy', false);
    return true;
  }

  scheduleSilentUpdateCheck() {
    if (this.hasCheckedAppUpdate || !this.privacyAgreed) {
      return;
    }
    this.hasCheckedAppUpdate = true;
    this.updateCheckTimer = setTimeout(() => {
      this.updateCheckTimer = -1;
      try {
        const context = getContext(this) as common.UIAbilityContext;
        AppGalleryHelper.checkAppUpdate(context, true).catch(() => {});
      } catch (error) {
        console.warn(`[Index] silent update check skipped: ${error}`);
      }
    }, 1800);
  }

  onPageShow() {
    this.context = getContext(this) as common.UIAbilityContext;
    this.bootstrapPage();
  }

  async bootstrapPage() {
    const agreed = await this.ensurePrivacyAgreement();
    if (!agreed) {
      return;
    }
    await this.restoreSavedAuth();
    this.scheduleSilentUpdateCheck();
  }

  async restoreSavedAuth() {
    const context = getContext(this) as common.UIAbilityContext;
    this.serverHost = await RdbUtils.loadKousouServerHost(context, CommonConstants.BITSTRIPE_KOUSOU_DEFAULT_HOST);
    BitstripeApiService.setServerHost(this.serverHost);
    const savedAuth = await RdbUtils.loadKousouAuth(context);
    if (savedAuth) {
      const authChanged = this.userId !== savedAuth.userId || this.appToken !== savedAuth.token;
      this.userId = savedAuth.userId;
      this.appToken = savedAuth.token;
      this.accountLabel = savedAuth.accountLabel;
      await this.refreshLocalRecordCount();
      this.syncWithServer(authChanged);
      return;
    }
    this.userId = 'local';
    this.appToken = '';
    this.accountLabel = '未登录';
    await this.refreshLocalRecordCount();
  }

  goLogin() {
    router.pushUrl({ url: CommonConstants.LOGIN_PAGE_URL });
  }

  syncWithServer(force: boolean = false) {
    if (!this.appToken || this.userId === 'local') {
      return;
    }
    const now = Date.now();
    if (this.syncInFlight) {
      return;
    }
    if (!force && this.lastSyncAttemptAt > 0 && now - this.lastSyncAttemptAt < Index.SYNC_COOLDOWN_MS) {
      return;
    }
    this.syncInFlight = true;
    this.lastSyncAttemptAt = now;
    let uploadedCount = 0;
    let pulledCount = 0;
    const context = getContext(this) as common.UIAbilityContext;
    RdbUtils.migrateLocalRecordsToUser(this.userId).catch(() => 0).then(() => {
      return RdbUtils.queryPendingRecords(this.userId);
    }).then((records: Array<AccountRecordInput>) => {
      const tasks = records.map((record: AccountRecordInput) => {
        const amt = Number(record.AMOUNT);
        if (!Number.isFinite(amt) || amt <= 0 || amt > 9999999999.99) {
          console.warn(`[ServerSync] skip invalid local record amount=${record.AMOUNT} id=${record.RECORD_ID}`);
          return Promise.resolve();
        }
        return BitstripeApiService.createRecord(this.appToken, record).then(() => {
          uploadedCount += 1;
          return RdbUtils.markRecordSynced(record.RECORD_ID ?? '').then(() => {});
        }).catch((err: BusinessError) => {
          console.warn(`[ServerSync] upload pending record failed id=${record.RECORD_ID}, msg=${err.message}`);
        });
      });
      return Promise.all(tasks);
    }).then(() => {
      return RdbUtils.getKousouLastSyncAt(context);
    }).then((lastSyncAt: string) => {
      return BitstripeApiService.syncRecords(this.appToken, lastSyncAt);
    }).then((records: ServerAccountRecord[]) => {
      pulledCount = records.length;
      const tasks = records.map((record) => {
        return RdbUtils.upsertServerRecord({
          RECORD_ID: record.recordId,
          TAG: record.tag,
          TAG_ID: record.tagId ?? 0,
          IS_USER_TAG: record.isUserTag ? 1 : 0,
          TYPE: record.type,
          AMOUNT: record.amount,
          USER_ID: this.userId,
          NOTE: record.note,
          SYNC_STATUS: 'SYNCED',
          CREATE_AT: record.occurredAt,
          UPDATED_AT: record.updatedAt,
          DEVICE_ID: record.deviceId,
          VERSION: record.version,
          IS_DELETED: record.isDeleted ? 1 : 0
        });
      });
      return Promise.all(tasks).then(() => {
        const serverUpdatedAtList = records
          .map((record: ServerAccountRecord) => record.serverUpdatedAt ?? '')
          .filter((value: string) => value.length > 0)
          .sort();
        const lastSyncAt = serverUpdatedAtList.length > 0 ? serverUpdatedAtList[serverUpdatedAtList.length - 1] : '';
        if (lastSyncAt) {
          return RdbUtils.saveKousouLastSyncAt(context, lastSyncAt);
        }
        return Promise.resolve();
      });
    }).then(() => {
      this.refreshLocalRecordCount();
      if (uploadedCount > 0 || pulledCount > 0 || force) {
        this.syncRevision += 1;
      }
      if (uploadedCount > 0) {
        promptAction.showToast({
          message: `已无损同步 ${uploadedCount} 笔本地账单至云端`,
          shadow: ShadowStyle.OUTER_DEFAULT_SM,
          alignment: Alignment.Top,
          backgroundColor: '#a6f499'
        });
      }
    }).catch((error: BusinessError) => {
      console.error(`[ServerSync] sync failed, code=${error.code}, message=${error.message}`);
    }).finally(() => {
      this.syncInFlight = false;
    });
  }

  async recognizeReceiptImage() {
    if (this.ocrLoading) {
      return;
    }
    this.ocrLoading = true;
    try {
      if (!this.appToken || this.userId === 'local') {
        AlertDialog.show({
          title: '登录解锁 AI 拍照识票',
          message: 'AI 票据识别与云端同步需登录华为账号，当前本机账单将在登录后自动无损合并至云端。',
          autoCancel: true,
          alignment: DialogAlignment.Center,
          primaryButton: {
            value: '继续本地记账',
            action: () => {}
          },
          secondaryButton: {
            value: '一键华为登录',
            fontColor: '#2f7468',
            action: () => {
              this.goLogin();
            }
          }
        });
        return;
      }
      const result = await ReceiptOcrService.recognizeFromPicker(this.appToken);
      if (!result) {
        return;
      }
      this.smartText = result.text;
      const sanitizedItems: ReceiptRecognitionItem[] = [];
      for (let i = 0; i < result.items.length; i++) {
        const item = result.items[i];
        const cleaned = `${item.amount ?? ''}`.replace(/[^\d.-]/g, '');
        const numericAmount = Math.abs(Number(cleaned));
        if (!Number.isFinite(numericAmount) || numericAmount <= 0 || numericAmount > 9999999999.99) {
          continue;
        }
        const normalized: ReceiptRecognitionItem = {
          description: item.description ?? result.text,
          amount: Number(numericAmount.toFixed(2)).toString(),
          type: item.type === 'income' ? 'income' : 'cost',
          category: item.category || result.tag || '日用品',
          date: item.date,
          selected: true
        };
        sanitizedItems.push(normalized);
      }
      this.receiptItems = sanitizedItems;
      if (result.amount) {
        this.parsedAmount = result.amount;
      }
      if (result.tag) {
        const tag = INIT_TAG.find((item) => item.name === result.tag);
        if (tag) {
          this.selectedTag = tag;
        }
      }
      if (this.receiptItems.length === 0) {
        this.applyOnDeviceAi();
      }
    } catch (error) {
      const err = error as BusinessError;
      promptAction.showToast({message: `图片识别失败 ${err.message ?? ''}`, shadow: ShadowStyle.OUTER_DEFAULT_SM , alignment: Alignment.Top, backgroundColor: '#ffcac8'})
    } finally {
      this.ocrLoading = false;
    }
  }

  applyOnDeviceAi() {
    const intent = OnDeviceAccountingAiService.parse(this.smartText);
    if (!intent) {
      promptAction.showToast({message: '未识别到金额或分类', shadow: ShadowStyle.OUTER_DEFAULT_SM , alignment: Alignment.Top, backgroundColor: '#ffcac8'})
      return;
    }
    this.selectedTag = intent.tag;
    this.parsedAmount = intent.amount;
    this.currentMenu = 'money';
    promptAction.showToast({message: `已识别 ${intent.tag.name} ¥${intent.amount}`, shadow: ShadowStyle.OUTER_DEFAULT_SM , alignment: Alignment.Top, backgroundColor: '#a6f499'})
  }

  saveReceiptItems() {
    if (!this.appToken || this.userId === 'local') {
      promptAction.showToast({message: '请先登录华为账号', shadow: ShadowStyle.OUTER_DEFAULT_SM , alignment: Alignment.Top, backgroundColor: '#ffcac8'})
      this.goLogin();
      return;
    }
    if (this.receiptItems.length === 0) {
      return;
    }
    const validItems: ReceiptRecognitionItem[] = [];
    for (let i = 0; i < this.receiptItems.length; i++) {
      const item = this.receiptItems[i];
      const num = Number(item.amount);
      if (Number.isFinite(num) && num > 0 && num <= 9999999999.99) {
        const cleanItem: ReceiptRecognitionItem = {
          description: item.description,
          amount: Number(num.toFixed(2)).toString(),
          type: item.type === 'income' ? 'income' : 'cost',
          category: item.category || '日用品',
          date: item.date,
          selected: item.selected
        };
        validItems.push(cleanItem);
      }
    }
    if (validItems.length === 0) {
      promptAction.showToast({message: '金额需大于 0，无可入账项目', shadow: ShadowStyle.OUTER_DEFAULT_SM , alignment: Alignment.Top, backgroundColor: '#ffcac8'})
      return;
    }
    BitstripeApiService.batchCreateRecords(this.appToken, validItems).then(() => {
      this.receiptItems = [];
      this.smartText = '';
      this.parsedAmount = '';
      this.selectedTag = null;
      this.syncWithServer(true);
      promptAction.showToast({message: '票据项目已入账', shadow: ShadowStyle.OUTER_DEFAULT_SM , alignment: Alignment.Top, backgroundColor: '#a6f499'})
    }).catch((error: BusinessError) => {
      promptAction.showToast({message: `批量入账失败 ${error.message ?? ''}`, shadow: ShadowStyle.OUTER_DEFAULT_SM , alignment: Alignment.Top, backgroundColor: '#ffcac8'})
    });
  }

  build() {
    RelativeContainer() {
      Flex({ direction: FlexDirection.Column, justifyContent: FlexAlign.SpaceBetween }) {
        if (this.currentMenu === 'home') {
          this.homeBuilder()
        } else if (this.currentMenu === 'money') {
          this.countBuilder()
        } else if (this.currentMenu === 'statistics') {
          this.statisticsBuilder()
        } else if (this.currentMenu === 'wishlist') {
          this.wishlistBuilder()
        } else {
          this.settingsBuilder()
        }

        Flex({ direction: FlexDirection.Row, justifyContent: FlexAlign.Center }) {
          ForEach(['home', 'money', 'statistics', 'wishlist', 'settings'], (item: string) => {
            Column() {
              Image($rawfile(`icons/${this.getMenuIcon(item)}`))
                .width(24)
                .height(24)
                .fillColor(item === this.currentMenu ? '#2f7468' : '#8d9996')
              Text(this.getMenuTitle(item))
                .fontSize(12)
                .fontColor(item === this.currentMenu ? '#2f7468' : '#8d9996')
                .padding({ top: 10 })
            }
            .width('20%')
            .height('100%')
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              this.currentMenu = item;
            })
          }, (item: string) => item)
        }
        .height(68)
        .padding({ top: 5, bottom: 5 })
        .width('100%')
        .backgroundColor('#f7f8f3')
      }
      .width('100%')
      .height('100%')
    }
  }
}
