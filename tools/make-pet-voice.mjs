// 把桌宠的撒娇台词烘成本地音频（mp3），运行时完全不联网。
//
// 声音来自 Microsoft Edge 的「朗读」神经网络音色（就是 Edge 浏览器里的那套），
// 这里只借用它的在线合成接口把台词烘一次，生成的 mp3 存在 desktop-pet/voice/ 下，
// 桌宠平时直接播本地文件，断网也能用。
//
// 用法：
//   node tools/make-pet-voice.mjs                          # 默认音色（xiaoyi 包），烘全部台词
//   node tools/make-pet-voice.mjs --voice zh-CN-XiaoxiaoNeural            # 再烘一个音色包，右键菜单里就能选
//   node tools/make-pet-voice.mjs --voice zh-CN-liaoning-XiaobeiNeural --label "俏皮的"
//   node tools/make-pet-voice.mjs --text "喵…摸摸头嘛" --out tools/voice-samples --name demo
//
// 每个音色包落在 desktop-pet\voice\<包名>\，包名默认取音色短名（xiaoyi / xiaoxiao / xiaobei…）。
// 只用 Node 自带能力，不需要 npm install。

import { createHash, randomBytes, randomUUID } from "node:crypto";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

// Edge Read Aloud 的公开客户端标识：不是账号密钥，也不是本项目的私有凭据。
// 上游若变更，可通过环境变量覆盖。
const TRUSTED_CLIENT_TOKEN = process.env.EDGE_TRUSTED_CLIENT_TOKEN || "6A5AA1D4EAFF4E9FB37E23D68491D6F4";
const SEC_MS_GEC_VERSION = "2-143.0.3650.75";
const EDGE_VERSION = "143.0.3650.75";
const EDGE_COPYRIGHT = "Copyright (C) Microsoft Corporation. All rights reserved.";
const WSS = "wss://speech.platform.bing.com/consumer/speech/synthesize/readaloud/edge/v1";
const OUTPUT_FORMAT = "audio-24khz-48kbitrate-mono-mp3";

const swapHalves = (v) => ((v << 16) | (v >>> 16)) >>> 0;
const SWAP_FIRST = { word: 0xef0569fb, sum: 0x76f50f34, product: 0xc3efea97 };
const SWAP_SECOND = { word: 0xc31713db, sum: 0x1881ce3c, product: 0x35bd1ec9 };
const MIX_FIRST = [0xcf98b111, 0x87085b9f, 0x12ceb96d, 0x257e1d83];
const MIX_SECOND = [0xa27416f5, 0xd38396ff, 0x7c932b89, 0xbfa49f69];

function swapTerm(word, key, m) {
  const sum = Math.imul(word, key) + Math.imul(swapHalves(word), m.word);
  const product = Math.imul(swapHalves(sum), m.sum) >>> 0;
  return (Math.imul(swapHalves(product), m.product) + product) >>> 0;
}

function swapAndMultiply(value, multipliers) {
  for (const m of multipliers) value = Math.imul(swapHalves(value), m) >>> 0;
  return value;
}

// Sec-MS-GEC v2：微软给 Edge 朗读接口加的时间令牌，<CS64>-<SHA256>
function secMsGecV2() {
  let ticks = Math.floor(Date.now() / 1000) + 11644473600;
  ticks -= ticks % 300; // 每 5 分钟一个窗口
  const message = new TextEncoder().encode(`${EDGE_COPYRIGHT}${ticks * 1e7}${TRUSTED_CLIENT_TOKEN}`);
  const digest = createHash("sha256").update(message).digest();

  const firstKey = (digest.readUInt32LE(0) | 1) >>> 0;
  const secondKey = (digest.readUInt32LE(4) | 1) >>> 0;
  const padded = Buffer.alloc(Math.ceil(message.length / 8) * 8);
  Buffer.from(message).copy(padded);

  let swapSum = 0;
  let lastSwap = 0;
  let mix = 0;
  let mixSum = 0;
  for (let offset = 0; offset < padded.length; offset += 8) {
    const first = padded.readUInt32LE(offset);
    const second = padded.readUInt32LE(offset + 4);
    const firstSwap = swapTerm(first, firstKey, SWAP_FIRST);
    lastSwap = swapTerm(second, secondKey, SWAP_SECOND);
    swapSum = (swapSum + firstSwap + lastSwap) >>> 0;
    mix = swapAndMultiply(Math.imul(mix + first, firstKey), MIX_FIRST);
    mixSum = (mixSum + mix) >>> 0;
    mix = swapAndMultiply(Math.imul(mix + second, secondKey), MIX_SECOND);
    mixSum = (mixSum + mix) >>> 0;
  }
  const checksum = Buffer.alloc(8);
  checksum.writeUInt32LE((lastSwap ^ mix) >>> 0, 0);
  checksum.writeUInt32LE((swapSum ^ mixSum) >>> 0, 4);
  return `${checksum.toString("hex").toUpperCase()}-${digest.toString("hex").toUpperCase()}`;
}

const escapeXml = (s) =>
  s
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&apos;");

function synthesize({ text, voice, pitch, rate, volume }) {
  return new Promise((resolvePromise, reject) => {
    const requestId = randomUUID().replace(/-/g, "");
    const url =
      `${WSS}?TrustedClientToken=${TRUSTED_CLIENT_TOKEN}&ConnectionId=${requestId}` +
      `&Sec-MS-GEC=${encodeURIComponent(secMsGecV2())}&Sec-MS-GEC-Version=${SEC_MS_GEC_VERSION}`;

    const ws = new WebSocket(url, {
      headers: {
        Pragma: "no-cache",
        "Cache-Control": "no-cache",
        Origin: "chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold",
        "Accept-Encoding": "gzip, deflate, br, zstd",
        "Accept-Language": "en-US,en;q=0.9",
        "User-Agent": `Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/${EDGE_VERSION} Safari/537.36 Edg/${EDGE_VERSION}`,
        Cookie: `muid=${randomBytes(16).toString("hex").toUpperCase()};`,
      },
    });
    ws.binaryType = "arraybuffer";

    const chunks = [];
    let settled = false;
    const finish = (error) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      try {
        ws.close();
      } catch {}
      if (error) reject(error);
      else resolvePromise(Buffer.concat(chunks));
    };
    const timer = setTimeout(() => finish(new Error(`合成超时：${text}`)), 45000);

    ws.addEventListener("open", () => {
      const ts = new Date().toISOString();
      ws.send(
        `X-Timestamp:${ts}\r\nContent-Type:application/json; charset=utf-8\r\nPath:speech.config\r\n\r\n` +
          JSON.stringify({
            context: {
              synthesis: {
                audio: {
                  metadataoptions: { sentenceBoundaryEnabled: "false", wordBoundaryEnabled: "false" },
                  outputFormat: OUTPUT_FORMAT,
                },
              },
            },
          })
      );
      ws.send(
        `X-RequestId:${requestId}\r\nContent-Type:application/ssml+xml\r\nX-Timestamp:${ts}Z\r\nPath:ssml\r\n\r\n` +
          `<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='zh-CN'>` +
          `<voice name='${voice}'><prosody pitch='${pitch}' rate='${rate}' volume='${volume}'>` +
          `${escapeXml(text)}</prosody></voice></speak>`
      );
    });

    ws.addEventListener("message", (event) => {
      if (typeof event.data === "string") {
        if (event.data.includes("turn.end")) finish(null);
        return;
      }
      const buffer = Buffer.from(event.data);
      const headerLength = buffer.readUInt16BE(0);
      const header = buffer.subarray(2, 2 + headerLength).toString("utf8");
      if (header.includes("Path:audio")) chunks.push(buffer.subarray(2 + headerLength));
    });

    ws.addEventListener("error", () => finish(new Error(`连接失败：${text}`)));
    ws.addEventListener("close", (event) => {
      if (settled) return;
      const reason = event.reason ? ` ${event.reason}` : "";
      finish(new Error(`连接在合成完成前关闭（${event.code}${reason}）：${text}`));
    });
  });
}

function parseArgs(argv) {
  const here = dirname(fileURLToPath(import.meta.url));
  const args = {
    voice: "zh-CN-XiaoyiNeural",
    pitch: "+4%",
    rate: "-8%",
    volume: "+0%",
    out: "",
    pack: "",
    label: "",
    text: "",
    name: "",
  };
  for (let i = 0; i < argv.length; i += 2) {
    const key = argv[i].replace(/^--/, "");
    if (!(key in args)) throw new Error(`未知参数：${argv[i]}`);
    args[key] = argv[i + 1];
  }
  args.short = args.voice.replace(/^zh-(CN|TW|HK)-/, "").replace(/Neural$/, "").toLowerCase();
  if (!args.pack) args.pack = args.short;
  if (!args.out && !args.text) args.out = join(here, "..", "desktop-pet", "voice", args.pack);
  args.out = resolve(args.out || join(here, "..", "desktop-pet", "voice", args.pack));
  args.label ||= DEFAULT_LABELS[args.short] ?? args.short;
  return args;
}

const DEFAULT_LABELS = {
  xiaoyi: "软软的（Xiaoyi）",
  xiaoxiao: "温柔的（Xiaoxiao）",
  xiaobei: "俏皮的（Xiaobei）",
  "liaoning-xiaobei": "俏皮的（Xiaobei）",
  xiaoni: "爽利的（Xiaoni）",
  "shaanxi-xiaoni": "爽利的（Xiaoni）",
  hiugaai: "港味的（HiuGaai）",
};

function parseLines(source) {
  const start = source.indexOf("$script:CoquetteLines = @(");
  if (start < 0) throw new Error("pet-app.ps1 里找不到 $script:CoquetteLines");
  const body = source.slice(start + "$script:CoquetteLines = @(".length);
  const end = body.indexOf("\n)");
  if (end < 0) throw new Error("撒娇台词数组没有正常结束");
  return [...body.slice(0, end).matchAll(/'([^']*)'/g)].map((m) => m[1]);
}

const args = parseArgs(process.argv.slice(2));
const root = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const texts = args.text ? [args.text] : parseLines(await readFile(join(root, "desktop-pet", "pet-app.ps1"), "utf8"));
const shortVoice = args.short;

console.log(`voice=${args.voice} pitch=${args.pitch} rate=${args.rate} lines=${texts.length}`);
console.log(`pack=${args.pack} label=${args.label}`);
console.log(`out=${args.out}`);
await mkdir(args.out, { recursive: true });

const manifestPath = join(args.out, "manifest.json");
let manifest = { voice: args.voice, label: args.label, pitch: args.pitch, rate: args.rate, files: {} };
if (!args.text) {
  try {
    manifest = JSON.parse(await readFile(manifestPath, "utf8"));
    manifest.voice = args.voice;
    manifest.label = args.label;
    manifest.pitch = args.pitch;
    manifest.rate = args.rate;
    manifest.files ??= {};
  } catch {}
}

for (const [index, text] of texts.entries()) {
  const name = args.name ? `${args.name}.mp3` : `${shortVoice}-${String(index + 1).padStart(2, "0")}.mp3`;
  const audio = await synthesize({ text, voice: args.voice, pitch: args.pitch, rate: args.rate, volume: args.volume });
  if (audio.length < 1500) throw new Error(`音频太小，可能被服务拒了：${text}`);
  await writeFile(join(args.out, name), audio);
  if (!args.text) manifest.files[text] = name;
  console.log(`  ${name}  ${audio.length} bytes  ${text}`);
}

if (!args.text) {
  await writeFile(manifestPath, JSON.stringify(manifest, null, 2) + "\n", "utf8");
  console.log(`manifest: ${manifestPath}`);
}
