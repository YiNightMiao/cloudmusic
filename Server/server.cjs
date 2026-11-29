const { createServer } = require('node:http')
const api = require('@neteasecloudmusicapienhanced/api')
const generateConfig = require('@neteasecloudmusicapienhanced/api/generateConfig')
const neteaseRequest = require('@neteasecloudmusicapienhanced/api/util/request')

const routes = new Map([
  ['/personalized', ['personalized', ['limit']]],
  ['/cloudsearch', ['cloudsearch', ['keywords', 'type', 'limit', 'offset']]],
  ['/playlist/track/all', ['playlist_track_all', ['id', 'limit', 'offset']]],
  ['/song/url/v1', ['song_url_v1', ['id', 'level']]],
  ['/lyric', ['lyric', ['id']]],
  ['/login/status', ['login_status', []]],
  ['/login/qr/key', ['login_qr_key', []]],
  ['/login/qr/create', ['login_qr_create', ['key']]],
  ['/login/qr/check', ['login_qr_check', ['key']]],
  ['/captcha/sent', ['captcha_sent', ['phone', 'ctcode']]],
  ['/login/cellphone', ['login_cellphone', ['phone', 'countrycode', 'captcha']]],
  ['/user/playlist', ['user_playlist', ['uid', 'limit', 'offset']]],
  ['/playlist/subscribe', ['playlist_subscribe', ['id', 't']]],
  ['/likelist', ['likelist', ['uid']]],
  ['/like', ['like', ['id', 'like']]],
])

function send(response, status, body) {
  response.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
  })
  response.end(JSON.stringify(body))
}

async function readBody(request) {
  let body = ''
  request.setEncoding('utf8')
  for await (const chunk of request) {
    body += chunk
    if (body.length > 16384) throw new Error('Request body exceeds limit')
  }
  const parsed = JSON.parse(body || '{}')
  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
    throw new Error('Expected a JSON object')
  }
  return parsed
}

async function handle(request, response) {
  const path = request.url.split('?', 1)[0]
  if (request.method === 'GET' && path === '/health') {
    send(response, 200, { code: 200 })
    return
  }
  const route = routes.get(path)
  if (!route || request.method !== 'POST') {
    send(response, 404, { code: 404, message: '接口不存在。' })
    return
  }
  if (!request.headers['content-type']?.startsWith('application/json')) {
    send(response, 415, { code: 415, message: '请求格式应为 JSON。' })
    return
  }

  let body
  try { body = await readBody(request) }
  catch { send(response, 400, { code: 400, message: '请求内容无效。' }); return }

  const [method, allowed] = route
  const params = Object.fromEntries([...allowed, 'cookie']
    .filter(key => typeof body[key] === 'string')
    .map(key => [key, body[key]]))
  if (method === 'login_cellphone' && !params.captcha) {
    send(response, 400, { code: 400, message: '请输入短信验证码。' })
    return
  }
  if (method === 'playlist_subscribe') {
    if (!params.cookie) {
      send(response, 401, { code: 301, message: '请先登录网易云账号。' })
      return
    }
    if (!/^[1-9]\d*$/.test(params.id ?? '') || (params.t !== '1' && params.t !== '2')) {
      send(response, 400, { code: 400, message: '歌单收藏参数无效。' })
      return
    }
  }
  try {
    const result = method === 'playlist_subscribe'
      ? await neteaseRequest(
        params.t === '1' ? '/api/playlist/subscribe' : '/api/playlist/unsubscribe',
        { id: params.id },
        { crypto: 'eapi', cookie: params.cookie }
      )
      : await api[method](params)
    send(response, result.status, result.body)
  } catch (failure) {
    const status = Number.isInteger(failure?.status) && failure.status >= 400 && failure.status <= 599
      ? failure.status : 502
    const code = typeof failure?.body?.code === 'number' ? failure.body.code : status
    const message = failure?.body?.message || failure?.body?.msg || '网易云接口暂时不可用，请稍后重试。'
    send(response, status, { code, message })
  }
}

async function start() {
  // The upstream startup initializes the protocol keys required by playback and login.
  await generateConfig()
  const host = process.env.HOST || '127.0.0.1'
  const port = Number(process.env.PORT || 3000)
  const server = createServer((request, response) => {
    handle(request, response).catch(() => {
      if (!response.headersSent) send(response, 500, { code: 500, message: 'API 服务暂时不可用。' })
      else response.destroy()
    })
  })
  server.on('error', () => {
    console.error('API service could not listen. Check HOST and PORT.')
    process.exitCode = 1
  })
  server.listen(port, host, () => console.log(`CloudMusic API listening on http://${host}:${port}`))
}

start().catch(() => {
  console.error('API service could not start. Check the port and dependency installation.')
  process.exitCode = 1
})
