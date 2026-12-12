package com.example.carwithin

import java.io.BufferedInputStream
import java.io.InputStream
import java.net.BindException
import java.net.Inet4Address
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.SynchronousQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

internal class BrowserFrameServer(
    address: Inet4Address,
    private val path: String,
    port: Int = DEFAULT_PORT,
    private val clock: () -> Long = { TimeUnit.NANOSECONDS.toMillis(System.nanoTime()) },
    fallbackPort: Int? = null,
) : AutoCloseable {
    private val server = try {
        bind(address, port)
    } catch (failure: BindException) {
        if (fallbackPort == null) throw failure
        bind(address, fallbackPort)
    }
    val port = server.localPort
    val url = "http://${address.hostAddress}:${server.localPort}$path/"
    private val clients = ConcurrentHashMap.newKeySet<Socket>()
    private val viewers = ConcurrentHashMap<String, Long>()
    private val workers = ThreadPoolExecutor(0, 4, 15, TimeUnit.SECONDS, SynchronousQueue()) { task ->
        Thread(task, "YadaFlow browser request").apply { isDaemon = true }
    }
    @Volatile private var frame: ByteArray? = null

    init {
        thread(name = "YadaFlow browser listener", isDaemon = true) {
            while (!server.isClosed) {
                val socket = runCatching { server.accept() }.getOrNull() ?: break
                clients.add(socket)
                try {
                    workers.execute {
                        try {
                            socket.use { runCatching { handle(it) } }
                        } finally {
                            clients.remove(socket)
                        }
                    }
                } catch (_: RejectedExecutionException) {
                    clients.remove(socket)
                    socket.close()
                }
            }
        }
    }

    fun publish(jpeg: ByteArray) {
        frame = jpeg
    }

    fun hasFrame(): Boolean = frame != null

    fun viewerCount(): Int {
        val now = clock()
        viewers.forEach { (viewer, lastSeen) ->
            if (now - lastSeen >= VIEWER_TIMEOUT_MS) viewers.remove(viewer, lastSeen)
        }
        return viewers.size
    }

    private fun markViewer(query: String) {
        val viewer = query.split('&').firstOrNull { it.startsWith("viewer=") }
            ?.removePrefix("viewer=")?.takeIf { it.matches(VIEWER_ID) } ?: return
        if (viewers.containsKey(viewer) || viewerCount() < MAX_VIEWERS) viewers[viewer] = clock()
    }

    private fun handle(socket: Socket) {
        socket.soTimeout = 2000
        val input = BufferedInputStream(socket.getInputStream())
        val request = readLine(input)?.split(' ') ?: return
        if (request.size != 3) return
        var bytes = 0
        while (true) {
            val line = readLine(input) ?: return
            if (line.isEmpty()) break
            bytes += line.length + 2
            if (bytes > 8192) return
        }
        val resource = request[1].substringBefore('?')
        when {
            request[0] != "GET" -> reply(socket, "405 Method Not Allowed", "text/plain", EMPTY)
            resource == "$path/" -> reply(socket, "200 OK", "text/html; charset=utf-8", PAGE)
            resource == "$path/frame.jpg" -> {
                markViewer(request[1].substringAfter('?', ""))
                val jpeg = frame
                if (jpeg == null) reply(socket, "503 Service Unavailable", "text/plain", EMPTY)
                else reply(socket, "200 OK", "image/jpeg", jpeg)
            }
            else -> reply(socket, "404 Not Found", "text/plain", EMPTY)
        }
    }

    private fun reply(socket: Socket, status: String, type: String, data: ByteArray) {
        val output = socket.getOutputStream().buffered()
        output.write(("HTTP/1.1 $status\r\nContent-Type: $type\r\nContent-Length: ${data.size}\r\n" +
            "Cache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nX-Content-Type-Options: nosniff\r\n" +
            "Connection: close\r\n\r\n").toByteArray(Charsets.US_ASCII))
        output.write(data)
        output.flush()
    }

    private fun readLine(input: InputStream): String? {
        val text = StringBuilder()
        repeat(2048) {
            when (val byte = input.read()) {
                -1 -> return null
                10 -> return text.toString().trimEnd('\r')
                else -> text.append(byte.toChar())
            }
        }
        return null
    }

    override fun close() {
        runCatching { server.close() }
        workers.shutdownNow()
        clients.forEach { runCatching { it.close() } }
        clients.clear()
        viewers.clear()
    }

    companion object {
        const val DEFAULT_PORT = 9888

        private fun bind(address: Inet4Address, port: Int): ServerSocket {
            val socket = ServerSocket()
            try {
                socket.reuseAddress = true
                socket.bind(InetSocketAddress(address, port))
                return socket
            } catch (failure: Exception) {
                runCatching { socket.close() }
                throw failure
            }
        }
        private const val VIEWER_TIMEOUT_MS = 3000L
        private const val MAX_VIEWERS = 64
        private val VIEWER_ID = Regex("[0-9a-z]{1,36}")
        private val EMPTY = ByteArray(0)
        private val PAGE = """
<!doctype html>
<html lang="zh-CN">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="referrer" content="no-referrer">
<title>YadaFlow</title>
<style>
*{box-sizing:border-box}
:root{color-scheme:dark}
body{margin:0;background:#080b11;color:#e5edf6;font:15px/1.5 system-ui,sans-serif}
[hidden]{display:none!important}
#stage{position:fixed;inset:0;display:grid;place-items:center}
#view{width:100%;height:100%;min-width:0;min-height:0}
#view[data-fixed]{background:#101722}
#screen{display:block;width:100%;height:100%;object-fit:contain}
#status{position:fixed;left:50%;bottom:12px;transform:translateX(-50%);margin:0;padding:8px 14px;border-radius:8px;background:#151b25;white-space:nowrap}
#size-settings{position:fixed;top:12px;right:12px;max-width:calc(100vw - 24px);max-height:calc(100vh - 24px);overflow:auto;border:1px solid #384653;border-radius:12px;background:#121a25;color:#eef4fa}
summary{padding:9px 12px;cursor:pointer;font-weight:650}
#size-settings[open] summary{border-bottom:1px solid #2e3b49}
.controls{width:min(310px,calc(100vw - 26px));display:grid;gap:10px;padding:12px}
.presets,.range-label{display:flex;align-items:center;justify-content:space-between;gap:8px}
.range-label output{color:#8cebd0;font-variant-numeric:tabular-nums}
input[type=range]{width:100%;margin:2px 0 0;accent-color:#8cebd0}
button,select{padding:5px 7px;border:1px solid #3a4959;border-radius:6px;background:#1a2532;color:inherit;font:inherit;cursor:pointer}
:focus-visible{outline:2px solid #8cebd0;outline-offset:2px}
.reset{justify-self:end}
</style>
<div id="stage">
  <div id="view"><img id="screen" alt="YadaFlow 投屏画面" hidden></div>
</div>
<p id="status" role="status">等待手机画面…</p>
<details id="size-settings">
  <summary>显示尺寸</summary>
  <div class="controls">
    <div class="presets">
      <label for="size-mode">显示区域</label>
      <select id="size-mode">
        <option value="auto">随窗口</option>
        <option value="480x272">4.3 寸 · 480×272</option>
        <option value="800x384">5 寸 · 800×384</option>
        <option value="960x384">6 寸 · 960×384</option>
        <option value="1024x448">7 寸 · 1024×448</option>
        <option value="custom">自定义</option>
      </select>
    </div>
    <div>
      <div class="range-label"><label for="view-width">宽度</label><output id="width-value" for="view-width"></output></div>
      <input id="view-width" type="range" min="320" max="1920" step="2" value="800">
    </div>
    <div>
      <div class="range-label"><label for="view-height">高度</label><output id="height-value" for="view-height"></output></div>
      <input id="view-height" type="range" min="160" max="1080" step="2" value="384">
    </div>
    <button class="reset" type="button" id="reset-size">恢复默认</button>
  </div>
</details>
<script>
const screen = document.getElementById('screen');
const status = document.getElementById('status');
const stage = document.getElementById('stage');
const view = document.getElementById('view');
const mode = document.getElementById('size-mode');
const width = document.getElementById('view-width');
const height = document.getElementById('view-height');
const widthValue = document.getElementById('width-value');
const heightValue = document.getElementById('height-value');

function updateSize() {
  const w = width.valueAsNumber;
  const h = height.valueAsNumber;
  widthValue.value = w + ' px';
  heightValue.value = h + ' px';
  if (mode.value === 'auto') {
    view.removeAttribute('data-fixed');
    view.style.width = '';
    view.style.height = '';
    return;
  }
  const fit = Math.min(1, stage.clientWidth / w, stage.clientHeight / h);
  view.setAttribute('data-fixed', '');
  view.style.width = w * fit + 'px';
  view.style.height = h * fit + 'px';
}

mode.addEventListener('change', () => {
  if (mode.value.includes('x')) {
    const dimensions = mode.value.split('x');
    width.value = dimensions[0];
    height.value = dimensions[1];
  }
  updateSize();
});
[width, height].forEach(slider => slider.addEventListener('input', () => {
  mode.value = 'custom';
  updateSize();
}));
document.getElementById('reset-size').addEventListener('click', () => {
  mode.value = 'auto';
  width.value = width.defaultValue;
  height.value = height.defaultValue;
  updateSize();
});
window.addEventListener('resize', updateSize);
updateSize();

const viewer = Date.now().toString(36) + Math.random().toString(36).slice(2);
let displayed = null;
async function refresh() {
  let delay = 125;
  try {
    const reply = await fetch('frame.jpg?viewer=' + viewer, {cache: 'no-store'});
    if (!reply.ok) throw new Error();
    const current = URL.createObjectURL(await reply.blob());
    screen.src = current;
    screen.hidden = false;
    status.hidden = true;
    if (displayed) URL.revokeObjectURL(displayed);
    displayed = current;
  } catch {
    status.hidden = false;
    status.textContent = displayed ? '等待手机恢复投屏…' : '等待手机画面…';
    delay = 500;
  } finally {
    setTimeout(refresh, delay);
  }
}
refresh();
</script>
</html>""".trimIndent().toByteArray(Charsets.UTF_8)
    }
}
