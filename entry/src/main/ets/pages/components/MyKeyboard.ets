import { promptAction } from '@kit.ArkUI';
import RdbUtils, { AccountRecordInput } from '../../common/rdbUtils/RdbUtils';
import { BusinessError } from '@kit.BasicServicesKit';
import { BitstripeApiService } from '../../common/server/BitstripeApiService';
import { Tag } from './Money';

@CustomDialog
struct CustomDialogExample {
  controller: CustomDialogController = new CustomDialogController({
    builder: CustomDialogExample({}),
  })

  build() {
    Column() {
      Text('我是内容')
        .fontSize(20)
        .margin({ top: 10, bottom: 10 })
    }
  }
}

@Component
export struct MyKeyboard {

  @State idx: string[] = [
    '',
    '1', '2', '3', '删除',
    '4', '5', '6', '+',
    '7', '8', '9', '-',
    '.', '0', '清零', '完成',
  ];

  @State totalValue: string = '0';

  @Link selectedTag: Tag | null;
  @Watch('handleParsedAmountChange') @Link parsedAmount: string;
  @Link smartText: string;
  @Link noteText: string;
  @Link userId: string;
  @Link appToken: string;
  @Link currentMenu: string;
  @Link syncRevision: number;

  dialogController: CustomDialogController = new CustomDialogController({
    builder: CustomDialogExample(),
  })

  aboutToAppear() {
    this.handleParsedAmountChange();
  }

  handleParsedAmountChange() {
    if (this.parsedAmount) {
      this.totalValue = this.parsedAmount;
    }
  }

  transArray = (strArr: Array<string>) => {
    strArr.forEach((str, index) => {
      if(str === '') {
        strArr[index] = '0'
      }
    })

    return strArr.reduce((arr: Array<string>, val) => {
      // 数组最后一个是符号
      if(/(\+|-)/.test(val) || arr.length === 0){
        arr.push(val)
      } else {
        arr[arr.length-1] = arr[arr.length-1] + val
      }
      return arr
    }, [])
  }

  updateOutput: (text: string, output: string) => string = (text: string, output: string) => {
        if(['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'].includes(text)) {
          if(output === '0') {
            return text;
          } else if(/([+-])0$/.test(output)) {
            return output.slice(0, -1) + text
          } else {
            return output + text;
          }
        } else if(text === '+') {
          if(/\.$/.test(output)) {
          return output + '0' + text;
        } else if(/\D$/.test(output)){
          return output.slice(0, -1) + text
        } else if(output === '0') {
          return output
        } else {
          return output + text
        }
        } else if(text === '-') {
           if(/\.$/.test(output)) {
          return output + '0' + text;
        } else if(/\D$/.test(output)){
          return output.slice(0, -1) + text
        } else if(output === '0') {
          return '0'
        } else {
          return output + text
        }
        } else if(text === '.') {
          if(/(\.\d*|\D)$/.test(output)) {
          return output;
        } else {
          return output + '.';
        }
        } else if(text === '删除') {
          if(output.length > 1) {
          return output.slice(0, -1) || '0';
        } else {
          return '0'
        }
        } else if(text === '清零') {
          return '0';
        } else if(text === '完成') {
          let strArr = output.split(/(\+|-)/)
          let newStrArr = this.transArray(strArr)
          let total = newStrArr.reduce((sum, cur)=> {
            return sum + parseFloat((cur))
          }, 0.0)
          return total.toString()
        } else {
          return '0'
        }

  }

  layoutOptions: GridLayoutOptions = {
    regularSize: [1, 1],
    onGetRectByIndex: (index: number) => {
      if (index == 0) { // key1是“0”按键对应的index
        return [0, 0, 1, 4]
      } else {
        const adjusted = index - 1;
        return [Math.floor(adjusted / 4) + 1, adjusted % 4, 1, 1]
      }
    }
  }

  getTextAlign = (index: number) => {
    if(index === 0) {
      return TextAlign.End
    } else {
      return TextAlign.Center
    }
  }

  getTextPadding = (index: number) => {
    if(index === 0) {
      return 16
    } else {
      return 0
    }
  }

  getTextBg = (index: number) => {
    if(index === 16) {
      return '#f1c21a'
    } else {
      return '#fff'
    }
  }

  getTextContent = (index: number, item: string) => {
    if(index === 0) {
      return this.totalValue
    } else if(index === 16){
      if(this.totalValue === '' || /^-?\d+\.?\d*$/.test(this.totalValue)) {
        return '完成'
      } else {
        return '='
      }
    } else {
      return item
    }
  }

  showToast(message: string, backgroundColor: string) {
    try {
      promptAction.showToast({
        message,
        shadow: ShadowStyle.OUTER_DEFAULT_SM,
        alignment: Alignment.Top,
        backgroundColor
      })
    } catch (error) {
      const err = error as BusinessError;
      console.warn(`[Keyboard] toast skipped, code=${err.code}, message=${err.message}`);
    }
  }

  commitRecord(finalAmount: string) {
    if (!this.selectedTag) {
      return;
    }
    if (RdbUtils.getStore()) {
      const now = RdbUtils.nowIsoString();
      const record: AccountRecordInput = {
        RECORD_ID: RdbUtils.newRecordId(),
        TAG: this.selectedTag.name,
        TAG_ID: this.selectedTag.id,
        IS_USER_TAG: this.selectedTag.isUserTag ? 1 : 0,
        TYPE: this.selectedTag.category,
        AMOUNT: finalAmount,
        USER_ID: this.userId,
        NOTE: this.noteText || this.smartText,
        CREATE_AT: now,
        UPDATED_AT: now,
        DEVICE_ID: RdbUtils.DEVICE_ID,
        VERSION: 1,
        IS_DELETED: 0,
        SYNC_STATUS: this.userId === 'local' ? 'LOCAL' : 'PENDING'
      };
      RdbUtils.insertAccount(record).then((recordId: number) => {
        if (this.userId === 'local') {
          RdbUtils.markSyncStatus(recordId, 'LOCAL').catch(() => {});
        } else if (!this.appToken) {
          RdbUtils.markSyncStatus(recordId, 'PENDING').catch(() => {});
        } else {
          BitstripeApiService.createRecord(this.appToken, record).then(() => {
            RdbUtils.markSyncStatus(recordId, 'SYNCED').catch((err: BusinessError) => {
              console.error(`[RdbInfo] mark sync status failed, code is ${err.code},message is ${err.message}`);
            });
          }).catch((err: BusinessError) => {
            console.error(`[ServerSync] create record failed, code is ${err.code},message is ${err.message}`);
            RdbUtils.markSyncStatus(recordId, 'PENDING').catch(() => {});
          });
        }
        this.syncRevision += 1;
        this.showToast(this.userId === 'local' ? '已记入本机，登录华为账号可同步云端' : '记账成功，已同步云端', '#a6f499');
        this.selectedTag = null;
        this.parsedAmount = '';
        this.smartText = '';
        this.noteText = '';
        this.currentMenu = 'home';
      }).catch((err: BusinessError) => {
        console.log(`[RdbInfo]ExecuteSql failed, code is ${err.code},message is ${err.message}`);
      });
    }
    this.totalValue = '0';
  }

  build() {
    Grid(undefined, this.layoutOptions) {
      ForEach(this.idx, (item: string, index: number) => {
        GridItem() {
          Text(this.getTextContent(index, item))
            .width('100%')
            .height(40)
            .border({width: 2, color: '#000', style: BorderStyle.Solid, radius: 8})
            .margin({top: 8})
            .fontSize(24)
            .fontColor('#111')
            .backgroundColor(this.getTextBg(index))
            .textAlign(this.getTextAlign(index))
            .padding({ right: this.getTextPadding(index) })
        }.onClick(() => {
          const text = item;
          if(text === '') {
            console.log("do nothing")
          } else if(text === '完成') {
            // If expression is pending evaluation (displayed as '='), evaluate first instead of submitting raw '+/-' string
            if (this.totalValue !== '' && !/^-?\d+\.?\d*$/.test(this.totalValue)) {
              const evaluated = this.updateOutput('完成', this.totalValue);
              const parsedNum = Number(evaluated);
              if (!Number.isFinite(parsedNum) || parsedNum <= 0) {
                this.totalValue = '0';
                this.showToast('金额必须大于 0', '#ffcac8');
                return;
              }
              this.totalValue = Number(parsedNum.toFixed(2)).toString();
              return;
            }
            const parsedAmountNum = Number(this.totalValue || '0');
            if(!this.selectedTag) {
              this.showToast('请先选择标签', '#ffcac8')
              return;
            }
            if(!Number.isFinite(parsedAmountNum) || parsedAmountNum <= 0) {
              this.totalValue = '0';
              this.showToast('请输入大于 0 的有效金额', '#ffcac8')
              return;
            }
            if(parsedAmountNum > 9999999999.99) {
              this.showToast('金额超出上限', '#ffcac8')
              return;
            }
            const finalAmount = Number(parsedAmountNum.toFixed(2)).toString();
            if (parsedAmountNum >= 100000) {
              AlertDialog.show({
                title: '大额记账确认',
                message: `当前金额 ¥${finalAmount} 较大，确认记录这笔账单吗？`,
                autoCancel: true,
                alignment: DialogAlignment.Center,
                primaryButton: {
                  value: '返回修改',
                  action: () => {}
                },
                secondaryButton: {
                  value: '确认记账',
                  fontColor: '#2f7468',
                  action: () => {
                    this.commitRecord(finalAmount);
                  }
                }
              });
              return;
            }
            this.commitRecord(finalAmount);
          } else {
            const result =  this.updateOutput(text, '' + this.totalValue)
            if(result.length > 20) return
            this.totalValue = result
          }
        })
      }, (item: string, index: number) => `${index}_${item}`)
    }
    .padding(16)
    .backgroundColor('#9bcabf')
    .columnsTemplate('1fr 1fr 1fr 1fr')
    .rowsTemplate('1fr 1fr 1fr 1fr 1fr')
    .columnsGap(16)
  }
}
