import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { util } from '@kit.ArkTS';
import { BitstripeApiService, ReceiptRecognitionItem, ReceiptRequestPayload } from '../server/BitstripeApiService';

export interface ReceiptOcrResult {
  imageUri: string;
  text: string;
  amount: string;
  tag: string;
  items: ReceiptRecognitionItem[];
}

interface ReceiptOcrRecognition {
  text: string;
  amount?: string;
  tag?: string;
  items?: ReceiptRecognitionItem[];
}

interface EncodedReceiptImage {
  imageBase64: string;
  mimeType: string;
}

export class ReceiptOcrService {
  private static readonly MAX_UPLOAD_DIMENSION: number = 1600;
  private static readonly JPEG_QUALITY: number = 85;

  static async recognizeFromPicker(token: string): Promise<ReceiptOcrResult | null> {
    const uri = await ReceiptOcrService.pickImage();
    if (!uri) {
      return null;
    }
    const result = await ReceiptOcrService.recognizeImage(token, uri);
    return {
      imageUri: uri,
      text: result.text,
      amount: result.amount ?? '',
      tag: result.tag ?? '',
      items: result.items ?? []
    };
  }

  private static async pickImage(): Promise<string> {
    const picker = new photoAccessHelper.PhotoViewPicker();
    const options = new photoAccessHelper.PhotoSelectOptions();
    options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
    options.maxSelectNumber = 1;

    const result = await picker.select(options);
    if (!result.photoUris || result.photoUris.length === 0) {
      return '';
    }
    return result.photoUris[0];
  }

  private static async recognizeImage(token: string, uri: string): Promise<ReceiptOcrRecognition> {
    const encoded = await ReceiptOcrService.readCompressedImageBase64(uri);
    const payload: ReceiptRequestPayload = {
      imageBase64: encoded.imageBase64,
      mimeType: encoded.mimeType,
      fileName: ReceiptOcrService.resolveFileName(uri, encoded.mimeType)
    };
    const response = await BitstripeApiService.recognizeReceipt(token, payload);
    if (!response.text && (!response.items || response.items.length === 0)) {
      throw new Error('LLM receipt recognition returned empty text');
    }
    const result: ReceiptOcrRecognition = {
      text: response.text,
      amount: response.amount,
      tag: response.tag,
      items: response.items
    };
    return result;
  }

  private static async readCompressedImageBase64(uri: string): Promise<EncodedReceiptImage> {
    let sourceFile: fileIo.File | null = null;
    let imageSource: image.ImageSource | null = null;
    let pixelMap: image.PixelMap | null = null;
    let imagePacker: image.ImagePacker | null = null;
    try {
      sourceFile = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY);
      const stat = fileIo.statSync(sourceFile.fd);
      const rawBuffer = new ArrayBuffer(stat.size);
      fileIo.readSync(sourceFile.fd, rawBuffer);
      try {
        imageSource = image.createImageSource(rawBuffer);
        const imageInfo = await imageSource.getImageInfo();
        const srcWidth = imageInfo.size.width;
        const srcHeight = imageInfo.size.height;
        let decodingOptions: image.DecodingOptions = { editable: false };
        if (srcWidth > ReceiptOcrService.MAX_UPLOAD_DIMENSION || srcHeight > ReceiptOcrService.MAX_UPLOAD_DIMENSION) {
          const scale = ReceiptOcrService.MAX_UPLOAD_DIMENSION / Math.max(srcWidth, srcHeight);
          decodingOptions = {
            editable: false,
            desiredSize: {
              width: Math.max(1, Math.round(srcWidth * scale)),
              height: Math.max(1, Math.round(srcHeight * scale))
            }
          };
        }
        pixelMap = await imageSource.createPixelMap(decodingOptions);
        imagePacker = image.createImagePacker();
        const packOpts: image.PackingOption = {
          format: 'image/jpeg',
          quality: ReceiptOcrService.JPEG_QUALITY
        };
        const packedBuffer = await imagePacker.packToData(pixelMap, packOpts);
        const compressedBytes = new Uint8Array(packedBuffer);
        if (compressedBytes.byteLength > 0 && compressedBytes.byteLength < rawBuffer.byteLength) {
          return {
            imageBase64: new util.Base64Helper().encodeToStringSync(compressedBytes),
            mimeType: 'image/jpeg'
          };
        }
      } catch (compressError) {
        console.warn(`[ReceiptOcrService] client compression skipped, using raw image: ${compressError}`);
      }
      const rawBytes = new Uint8Array(rawBuffer);
      return {
        imageBase64: new util.Base64Helper().encodeToStringSync(rawBytes),
        mimeType: ReceiptOcrService.resolveMimeType(uri)
      };
    } finally {
      if (imagePacker) {
        await imagePacker.release().catch(() => {});
      }
      if (pixelMap) {
        await pixelMap.release().catch(() => {});
      }
      if (imageSource) {
        await imageSource.release().catch(() => {});
      }
      if (sourceFile) {
        await fileIo.close(sourceFile).catch(() => {});
      }
    }
  }

  private static resolveMimeType(uri: string): string {
    const lowerUri = uri.toLowerCase();
    if (lowerUri.endsWith('.png')) {
      return 'image/png';
    }
    if (lowerUri.endsWith('.webp')) {
      return 'image/webp';
    }
    return 'image/jpeg';
  }

  private static resolveFileName(uri: string, mimeType: string): string {
    const segments = uri.split('/');
    const rawName = segments[segments.length - 1] || 'receipt.jpg';
    if (mimeType === 'image/jpeg' && !rawName.toLowerCase().endsWith('.jpg') && !rawName.toLowerCase().endsWith('.jpeg')) {
      return `${rawName}.jpg`;
    }
    return rawName;
  }
}
