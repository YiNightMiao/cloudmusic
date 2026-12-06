# 云间宣传片

The film is drawn entirely by `promo.html`: every frame is a function of time, with no screen recordings or video editing. It reuses the styles and images in `../Website`.

Open `promo.html` in Chrome to watch it loop. To render the 1920 × 1080, 30 fps MP4 (needs Chrome and ffmpeg):

```sh
npm i puppeteer-core
node render.mjs cloudmusic-promo.mp4
```
