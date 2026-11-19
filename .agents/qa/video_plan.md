# خطة أدوات إنتاج فيديو شرح إعداد النظام

## الأدوات المثبَّتة (محمولة، بلا PATH دائم ولا صلاحيات مدير)
| الأداة | الإصدار | المسار |
|---|---|---|
| ffmpeg / ffprobe (gyan essentials) | 9.0.2 | `D:\dev-cache\video-tools\ffmpeg\ffmpeg-9.0.2-essentials_build\bin\` |
| scrcpy | 5.0.1 | `D:\dev-cache\video-tools\scrcpy\scrcpy-win64-v5.0.1\scrcpy.exe` |
| edge-tts (داخل venv) | 7.3.1 | `D:\dev-cache\video-tools\tts-venv\Scripts\edge-tts.exe` |
| adb (موجود مسبقاً) | - | `D:\dev-cache\android-sdk\platform-tools\adb.exe` |

الأرشيفات الأصلية ffmpeg.zip وscrcpy.zip باقية تحت `D:\dev-cache\video-tools\`.

## ما نجح
- `ffmpeg -version` و`scrcpy --version` يعملان.
- تسجيل سطح المكتب 3 ثوانٍ بـgdigrab نجح (ملف mp4 صالح) وتم حذف الملف التجريبي.
- edge-tts ثُبّت وولّد 4 عينات mp3 بصوتي Salma وShakir.
- المجلد العربي أُنشئ سليماً وقُرئ بـGet-ChildItem.

## ما لم يُختبر / لم يعمل
- scrcpy مع هاتف فعلي: لم يُختبر عمداً (الهاتف مستعمل من عامل اختبار)؛ اكتُفي بـ`--version`.
- بديل SAPI دون اتصال: المثبّت فقط Microsoft David وZira (en-US). **لا يوجد صوت عربي**. للحصول عليه يلزم تثبيت حزمة لغة عربية من إعدادات ويندوز (يحتاج تغييراً في النظام، لم يُنفَّذ). البديل دون اتصال غير متاح حالياً.

## أوامر الاستعمال (PowerShell)
```powershell
$d='D:\dev-cache\video-tools'
$ff="$d\ffmpeg\ffmpeg-9.0.2-essentials_build\bin\ffmpeg.exe"
```
- تسجيل الشاشة:
  `& $ff -y -f gdigrab -framerate 30 -i desktop -c:v libx264 -pix_fmt yuv420p -crf 20 screen.mp4` (أضف `-t 60` لتحديد المدة؛ q لإيقافه)
- تسجيل الهاتف (ADB لهذه العملية فقط):
  ```
  $env:ADB='D:\dev-cache\android-sdk\platform-tools\adb.exe'
  & "$d\scrcpy\scrcpy-win64-v5.0.1\scrcpy.exe" --record=phone.mp4 --no-playback
  ```
  لا تشغّله والهاتف مشغول بعامل اختبار آخر.
- توليد الصوت (احفظ النص في ملف UTF-8 دون BOM):
  `& "$d\tts-venv\Scripts\edge-tts.exe" --file text.txt --voice ar-EG-SalmaNeural --rate=-10% --write-media out.mp3`
  الأصوات: `ar-EG-SalmaNeural` (أنثى)، `ar-EG-ShakirNeural` (ذكر). مع `--write-subtitles out.vtt` يُنتج توقيتاً للكلام.
- دمج الصوت مع الفيديو:
  `& $ff -y -i screen.mp4 -i voice.mp3 -map 0:v -map 1:a -c:v copy -c:a aac -shortest final.mp4`
- حرق ترجمة عربية SRT (ملف UTF-8؛ ضع SRT في مجلد العمل لتفادي مشاكل `:` في المسار):
  `& $ff -y -i final.mp4 -vf "subtitles=subs.srt:force_style='FontName=Cairo,FontSize=22,Alignment=2'" -c:a copy burned.mp4`
  (الخط Cairo موجود في المشروع؛ ثبّته أو اختر خطاً عربياً مثبتاً مثل Segoe UI.)

## Gemini TTS (بديل edge-tts؛ المالك رفض ShakirNeural)
- السكربت خارج المشروع: `D:\dev-cache\video-tools\gemini_tts.py` (Python 3.12 بلا مكتبات خارجية). يقرأ المفتاح من الملف المحلي داخل العملية ويرسله فقط في ترويسة `x-goog-api-key`.
- الأمر المختصر:
  `python D:\dev-cache\video-tools\gemini_tts.py --file text.txt --voice Charon --model gemini-2.5-flash-preview-tts --out out.mp3`
  (أو `--text "..."`؛ اختياري: `--style "..."` لتعليمة الأسلوب، `--max-chars`, `--gap`, `--retries`, `--sleep`, `--max-requests`). عيّن `PYTHONIOENCODING=utf-8` عند الطباعة العربية في PowerShell.
- التقسيم: على نهايات الجمل (`. ! ? ؟ …` وسطر جديد) بحد أقصى 600 حرف للجزء (افتراضي)، تُدمج الأجزاء بصمت 0.4 ثانية بين كل جزء، مع تأخير 4 ثوانٍ بين الطلبات، وتعليمة الأسلوب تُكرَّر في أول كل جزء. إعادة محاولة تلقائية عند 429/5xx (تحترم retryDelay) وعند غياب الصوت. سقف طلبات لكل تشغيل `--max-requests` (30).
- الصيغة: `POST v1beta/models/{model}:generateContent` مع `generationConfig.responseModalities=["AUDIO"]` و`speechConfig.voiceConfig.prebuiltVoiceConfig.voiceName`؛ الناتج PCM 24kHz 16-bit mono (النموذج 3.8 يعيد WAV) ثم mp3 عبر ffmpeg.
- نماذج 3.8 (`gemini-3.8-flash-tts`) تعتبر `text` نصاً حرفياً (تعليمات الأسلوب تُنطَق بصوت عالٍ) وأسلوبها يُمرَّر عبر `speech_metadata` في Interactions API؛ لذا مع 3.8 استعمل `--style ""` ما لم يُعتمد ذلك. الأفضل حالياً 2.5-flash أو 3.1-flash لأنهما تقبلان تعليمة الأسلوب في النص.
- **المفتاح لا يُكتب في المشروع ولا في git ولا في سجل/تقرير/متغير بيئة**: يبقى فقط في `D:\dev-cache\video-tools\secrets\google_ai_key.txt`. المفتاح ظهر في نص محادثة، فيُنصح بإلغائه وإنشاء بديل بعد انتهاء الفيديو.
- العينات: `فيديو شرح اعداد النظام - ممكن ترجمه -\عينات_الصوت_جوجل\` بأسماء `نموذج_صوت.mp3`؛ الحكم السمعي للمالك.

## العينات
`D:\PICPOS-ERP\فيديو شرح اعداد النظام - ممكن ترجمه -\عينات_الصوت\`
salma_normal.mp3 (~11.6ث)، salma_slow10.mp3 (~12.9ث)، shakir_normal.mp3 (~11.0ث)، shakir_slow10.mp3 (~12.2ث).

## محاذير
- edge-tts يحتاج اتصال إنترنت (خدمة Microsoft العصبية)، ولا مفتاح ولا حساب.
- المجلد `فيديو شرح اعداد النظام - ممكن ترجمه -` غير مضاف إلى git ولم يُعمل commit.
- في الفيديو والنص: لا تُذكر أي علامة تجارية أخرى غير PicPos.
- لم يُختبر دمج الصوت وحرق SRT فعلياً؛ الأوامر أعلاه قياسية وتحتاج تجربة عند أول استعمال.
## Owner decision (2026-11-19): voice
- Narration voice is gemini-2.5-flash-preview-tts with voice Algenib (male, Egyptian Arabic, medium tone). Chosen by the owner after listening to the samples. Use it for all chapters via D:\dev-cache\video-tools\gemini_tts.py.

