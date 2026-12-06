// Refraction through an SVG filter only works in Chromium; other browsers keep the blurred glass.
if (CSS.supports("backdrop-filter", "url(#liquid)") && /Chrome\//.test(navigator.userAgent)) {
  document.documentElement.classList.add("liquid");
}
const calm = matchMedia("(prefers-reduced-motion: reduce)").matches;

// Specular highlight follows the pointer across each pane.
document.querySelectorAll("[data-glass]").forEach((pane) => {
  pane.addEventListener("pointermove", (event) => {
    const box = pane.getBoundingClientRect();
    pane.style.setProperty("--mx", `${event.clientX - box.left}px`);
    pane.style.setProperty("--my", `${event.clientY - box.top}px`);
  });
});

const seen = new IntersectionObserver((entries) => {
  for (const entry of entries) {
    if (!entry.isIntersecting) continue;
    entry.target.classList.add("in");
    seen.unobserve(entry.target);
  }
}, { threshold: 0.18 });
document.querySelectorAll(".reveal, .stage").forEach((node) => {
  const siblings = [...node.parentElement.children].filter((child) => child.classList.contains("reveal"));
  node.style.setProperty("--d", `${Math.max(0, siblings.indexOf(node)) * 0.09}s`);
  seen.observe(node);
});

const stage = document.querySelector("[data-parallax]");
const layers = stage ? [...stage.querySelectorAll("[data-depth]")] : [];
const ipad = document.querySelector("[data-tilt]");
let queued = false;
function onScroll() {
  queued = false;
  if (calm) return;
  const y = scrollY;
  for (const layer of layers) layer.style.setProperty("--py", `${y * layer.dataset.depth}px`);
  if (ipad) {
    const box = ipad.getBoundingClientRect();
    const progress = Math.min(1, Math.max(0, 1 - (box.top - innerHeight * 0.25) / (innerHeight * 0.75)));
    ipad.style.setProperty("--rx", `${(1 - progress) * 22}deg`);
    ipad.style.setProperty("--sc", 0.86 + progress * 0.14);
  }
}
addEventListener("scroll", () => { if (!queued) { queued = true; requestAnimationFrame(onScroll); } }, { passive: true });
onScroll();

// Word-timed lyric demo: [text, translation, side, seconds per character (a number, or one per character)]
const lyrics = [
  ["风走过没有开灯的街", "The wind walks an unlit street", "", 0.26],
  ["落在还没寄出的信笺", "and settles on a letter never sent", "", [0.2, 0.2, 0.22, 0.22, 0.24, 0.24, 0.3, 0.3, 0.9]],
  ["我听见远处慢下来的雨", "I hear the far rain slowing down", "right", 0.24],
  ["一滴一滴，数着窗边的夜", "drop by drop, counting the night", "right", [0.3, 0.3, 0.3, 0.3, 0.7, 0.22, 0.22, 0.22, 0.22, 0.22, 1]],
  ["留一点安静给明天", "Leave a little quiet for tomorrow", "", 0.3],
  ["让路上的灯慢慢熄灭", "let the street lamps fade out", "", [0.24, 0.24, 0.24, 0.24, 0.24, 0.5, 0.5, 0.4, 1.1]],
];
const list = document.getElementById("lyricList");
if (list) {
  const lines = lyrics.map(([text, translation, side, pace]) => {
    const line = document.createElement("div");
    line.className = `line ${side}`;
    let at = 0;
    const chars = [...text].map((glyph, index) => {
      const span = document.createElement("span");
      span.className = "ch";
      span.textContent = glyph;
      line.append(span);
      const length = Array.isArray(pace) ? pace[index] : pace;
      const timing = { span, start: at, length };
      at += length;
      return timing;
    });
    const note = document.createElement("small");
    note.textContent = translation;
    line.append(note);
    list.append(line);
    return { line, chars, length: at + 0.45 };
  });
  const total = lines.reduce((sum, line) => sum + line.length, 0) + 1.2;
  let current = -1;
  const frame = (now) => {
    let t = (now / 1000) % total;
    let active = lines.length - 1;
    for (let index = 0; index < lines.length; index++) {
      if (t < lines[index].length) { active = index; break; }
      t -= lines[index].length;
    }
    if (active !== current) {
      current = active;
      lines.forEach(({ line, chars }, index) => {
        line.classList.toggle("on", index === active);
        line.style.setProperty("--far", Math.min(3, Math.abs(index - active)));
        if (index !== active) chars.forEach(({ span }) => { span.style.setProperty("--p", 0); span.style.setProperty("--l", 0); });
      });
      list.style.transform = `translateY(${-lines[active].line.offsetTop + 60}px)`;
    }
    for (const { span, start, length } of lines[active].chars) {
      const p = Math.min(1, Math.max(0, (t - start) / length));
      span.style.setProperty("--p", p * 1.36);
      // Held notes rise slowly; quick syllables only nudge.
      span.style.setProperty("--l", Math.sin(Math.min(1, p) * Math.PI / 2) * Math.min(1, 0.45 + length));
    }
    requestAnimationFrame(frame);
  };
  if (calm) lines[0].line.classList.add("on"); else requestAnimationFrame(frame);
}

const typed = document.getElementById("typed");
if (typed) {
  const words = ["晴天", "周杰伦", "STAY", "风经过的地方"];
  let word = 0, shown = 0, erasing = false;
  const tick = () => {
    const text = words[word];
    shown += erasing ? -1 : 1;
    typed.textContent = text.slice(0, shown);
    let wait = erasing ? 60 : 130;
    if (!erasing && shown === text.length) { erasing = true; wait = 1700; }
    else if (erasing && shown === 0) { erasing = false; word = (word + 1) % words.length; wait = 350; }
    setTimeout(tick, wait);
  };
  if (calm) typed.textContent = words[0]; else tick();
}
