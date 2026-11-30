import { audio } from '@kit.AudioKit';
import { vibrator } from '@kit.SensorServiceKit';
import { AppSettings } from './AppSettings';

/**
 * 扫码反馈：按设置开关触发震动（SensorServiceKit）与提示音（AudioRenderer 合成短促正弦音，无需音频资源）。
 */
export class Feedback {
  private static renderer: audio.AudioRenderer | null = null;
  private static playing: boolean = false;

  static onScanResult(): void {
    if (AppSettings.getVibrate()) {
      Feedback.vibrate();
    }
    if (AppSettings.getSound()) {
      Feedback.beep();
    }
  }

  static vibrate(): void {
    try {
      vibrator.startVibration({ type: 'time', duration: 40 }, { id: 0, usage: 'touch' })
        .catch(() => {
          // 设备不支持震动时静默忽略
        });
    } catch (err) {
      // ignore
    }
  }

  static beep(): void {
    if (Feedback.playing) {
      return;
    }
    Feedback.playing = true;
    try {
      const samplingRate = 44100;
      const durationMs = 120;
      const totalSamples = Math.floor(samplingRate * durationMs / 1000);
      const buffer = new ArrayBuffer(totalSamples * 2);
      const view = new DataView(buffer);
      for (let i = 0; i < totalSamples; i++) {
        // 1046Hz 短提示音，首尾 10ms 线性淡入淡出防爆音
        let sample = Math.sin(2 * Math.PI * 1046 * i / samplingRate);
        const fade = 4410;
        let envelope = 1;
        if (i < fade) {
          envelope = i / fade;
        } else if (i > totalSamples - fade) {
          envelope = (totalSamples - i) / fade;
        }
        sample = sample * envelope * 0.4;
        view.setInt16(i * 2, Math.floor(sample * 32767), true);
      }
      Feedback.createAndWrite(buffer).catch(() => {
        Feedback.playing = false;
      });
    } catch (err) {
      Feedback.playing = false;
    }
  }

  private static async createAndWrite(buffer: ArrayBuffer): Promise<void> {
    try {
      const options: audio.AudioRendererOptions = {
        streamInfo: {
          samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_44100,
          channels: audio.AudioChannel.CHANNEL_1,
          sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
          encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
        },
        rendererInfo: {
          content: audio.ContentType.CONTENT_TYPE_MUSIC,
          usage: audio.StreamUsage.STREAM_USAGE_NOTIFICATION,
          rendererFlags: 0
        }
      };
      let renderer = Feedback.renderer;
      if (renderer === null) {
        renderer = await audio.createAudioRenderer(options);
        Feedback.renderer = renderer;
      }
      await renderer.start();
      await renderer.write(buffer);
      await renderer.stop();
    } catch (err) {
      // 播放失败不影响扫码流程
    } finally {
      Feedback.playing = false;
    }
  }

  static release(): void {
    const renderer = Feedback.renderer;
    Feedback.renderer = null;
    if (renderer !== null) {
      try {
        renderer.release().catch(() => {
        });
      } catch (err) {
        // ignore
      }
    }
  }
}
