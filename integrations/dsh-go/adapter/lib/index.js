// AO 远端 Agent 端点适配层（dsh-Go 插件侧）
//
// 状态：v0.3。ask / stop 已接 DSH 内核，**未做浸泡与失败路径全覆盖**。
//
// 设计：
//   - 主动出站连 AO broker，不开入站端口；
//   - 订阅 hub/command/<id>，回 hub/command/<id>/ack；
//   - retained hub/device/<id>/status + LWT；
//   - ask：新建 DSH Agent（独立 session）→ followup → whenIdle → 取最终 assistant 文本；
//   - stop：cancel 当前 Agent；
//   - 单并发：一个 ask 未结束时新 ask 回 busy。
//
// 对内核的依赖（@deepseek-ai/dsh 0.3.x，非 dshGo v1 稳定性承诺）：
//   ctx.get('agents').create({sessionId, meta, agentOptions}) -> {agent, dispose}
//   agent.followup(message) / agent.whenIdle() / agent.cancel(cause)
//   agent.session.seq / agent.session.events
//   ctx.get('agentDefaultModel').currentSelection()
//   ctx.get('sessions')
//
// 依赖：mqtt（先在 adapter/ 里 `npm install`）。

import { readFileSync } from 'node:fs'
import { randomUUID } from 'node:crypto'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

export const name = 'agent-ops-dsh-go-adapter'

const HERE = dirname(fileURLToPath(import.meta.url))
const CONFIG_PATH = process.env.AO_ADAPTER_CONFIG || join(HERE, '..', 'config.json')
const TAG = '[ao-adapter]'
const VERSION = '0.3.0'

// 供测试核对「代码里的版本」与 package.json 一致，防漂移。
export const version = VERSION

const log = (...a) => console.log(TAG, ...a)
const now = () => Date.now()
const bytes = (s) => Buffer.byteLength(String(s ?? ''), 'utf8')

function loadConfig() {
  try {
    return JSON.parse(readFileSync(CONFIG_PATH, 'utf8'))
  } catch (e) {
    log(`未读到配置 ${CONFIG_PATH}: ${e.message}`)
    return null
  }
}

function readMaybe(p) {
  if (!p) return undefined
  try {
    return readFileSync(p)
  } catch (e) {
    log(`证书读不到 ${p}: ${e.message}`)
    return undefined
  }
}

// broker 认证：默认只送客户端证书（本地 aedes / 纯 mTLS broker）。
//
// 真 Edge-Hub 的 8883 listener 是 `allow_anonymous false` + `password_file`
// + `use_identity_as_username false`（见 config/mosquitto-pihub.conf）⇒ 光有证书
// 会在 CONNACK 阶段被拒；必须再送 username/password。字段可选，不配就和 0.2.0 一模一样。
//
// 规约：
//   - 空串视同未配置（方便把字段留在 config.example.json 里而不生效）；
//   - 只配 username 不配 password ⇒ 只送用户名（有的 broker 允许）；
//   - 只配 password 不配 username ⇒ **丢掉口令**并告警：MQTT 3.1.1 的「匿名 + 口令」
//     在 allow_anonymous false 的 broker 上必被拒，静默带着它只会让排障更难。
export function mqttAuth(cfg = {}) {
  const b = cfg.broker || {}
  const user = typeof b.username === 'string' ? b.username.trim() : ''
  const pass = typeof b.password === 'string' ? b.password : ''
  if (user === '') {
    if (pass !== '') log('broker.password 已配但没有 broker.username：已忽略口令（匿名+口令必被拒）')
    return {}
  }
  const out = { username: user }
  if (pass !== '') out.password = pass
  else log(`broker.username=${user} 未配 password：只送用户名`)
  return out
}

// 取一段区间内最后一条非空 assistant 文本。
function lastAssistantText(events, firstSeq) {
  let text = ''
  for (const ev of events) {
    if (ev.seq < firstSeq) continue
    if (ev.type !== 'assistant/message') continue
    const blocks = ev.data?.message?.content
    if (!Array.isArray(blocks)) continue
    const joined = blocks
      .filter((b) => b?.type === 'text')
      .map((b) => b.text)
      .join('')
    if (joined !== '') text = joined
  }
  return text
}

export function apply(ctx) {
  const state = {
    connected: false,
    job: null,
    adapter: VERSION,
    note: '',
  }

  const emitters = new Set()
  const stripText = () => {
    if (state.note === 'no_config') return 'AO: 未配置'
    if (state.note === 'no_mqtt') return 'AO: 缺依赖'
    if (!state.connected) return 'AO: 离线'
    return state.job ? `AO: ${state.job.cmd}` : 'AO: 在线'
  }
  const push = () => {
    for (const emit of emitters) {
      try {
        emit({ text: stripText() })
      } catch (e) {
        log(`状态条推送失败: ${e.message}`)
      }
    }
  }

  // 原生状态条 / 面板（只有装了 dsh-go 桥接的主机才有；没有就静默跳过）
  ctx.inject(['dshGo'], (ctx) => {
    ctx.dshGo.strip('ao-status', (scope, emit) => {
      emitters.add(emit)
      emit({ text: stripText() })
      return () => emitters.delete(emit)
    })
    ctx.dshGo.panel('ao-jobs', {
      view: () => ({
        v: 1,
        type: 'stack',
        children: [
          { type: 'text', text: state.connected ? 'AO 总线已连接' : 'AO 总线未连接' },
          {
            type: 'text',
            text: state.job
              ? `任务 ${state.job.cmd} · ${state.job.id}`
              : state.note
                ? `状态: ${state.note}`
                : '空闲',
          },
        ],
      }),
    })
  })

  const cfg = loadConfig()
  if (!cfg) {
    state.note = 'no_config'
    push()
    log('未配置；插件只提供原生状态条，不连 broker')
    return
  }

  let link = null
  let disposed = false
  let runtime = null // { agent, handle, cancelled, done }

  ctx.effect(() => () => {
    disposed = true
    try {
      runtime?.agent?.cancel?.({ kind: 'disposed' })
    } catch {
      // 关闭阶段不抛
    }
    if (!link) return
    try {
      link.client.publish(
        link.statusTopic,
        JSON.stringify({
          v: 1,
          id: link.deviceId,
          online: false,
          ts: now(),
          reason: 'shutdown',
        }),
        { qos: 1, retain: true },
      )
    } catch {
      // 关闭阶段不抛
    }
    try {
      link.client.end(true)
    } catch {
      // 关闭阶段不抛
    }
  })

  // mqtt 是可选依赖：没装时不要让整个引擎加载失败
  import('mqtt')
    .then(({ default: mqtt }) => {
      if (disposed) return
      link = start(mqtt, cfg, state, push, {
        ctx,
        getRuntime: () => runtime,
        setRuntime: (r) => {
          runtime = r
        },
      })
    })
    .catch((e) => {
      state.note = 'no_mqtt'
      push()
      log(`mqtt 依赖加载失败: ${e.message}；先在 adapter/ 里 npm install`)
    })
}

function start(mqtt, cfg, state, push, deps) {
  const deviceId = cfg.device_id
  const t = cfg.topics || {}
  const cmdTopic = t.command || `hub/command/${deviceId}`
  const ackTopic = t.ack || `hub/command/${deviceId}/ack`
  const statusTopic = t.status || `hub/device/${deviceId}/status`
  const limits = cfg.limits || {}
  const maxPrompt = limits.max_prompt_bytes ?? 16384
  const maxResult = limits.max_result_bytes ?? 32768
  const maxRuntime = limits.max_runtime_ms ?? 300000
  const dedupMs = limits.ack_dedup_ms ?? 600000
  const workdir = cfg.workdir || '/root/workspace'
  const seen = new Map()
  const auth = mqttAuth(cfg)
  // 只报「认证形状」，口令本身不进日志
  log(
    auth.username
      ? `broker 认证：客户端证书 + 用户名 ${auth.username}${auth.password ? ' + 口令' : '（无口令）'}`
      : 'broker 认证：仅客户端证书',
  )

  const client = mqtt.connect(cfg.broker.url, {
    clientId: `ao-${deviceId}`,
    clean: true,
    reconnectPeriod: 5000,
    connectTimeout: 10000,
    ca: readMaybe(cfg.broker.ca),
    cert: readMaybe(cfg.broker.cert),
    key: readMaybe(cfg.broker.key),
    rejectUnauthorized: cfg.broker.rejectUnauthorized !== false,
    ...auth,
    will: {
      topic: statusTopic,
      payload: JSON.stringify({
        v: 1,
        id: deviceId,
        online: false,
        ts: now(),
        reason: 'lwt',
      }),
      qos: 1,
      retain: true,
    },
  })

  const statusPayload = () =>
    JSON.stringify({
      v: 1,
      id: deviceId,
      online: state.connected,
      ts: now(),
      app: 'dsh-go',
      adapter: state.adapter,
      engine: state.connected ? 'running' : 'offline',
      job: state.job,
    })

  const ack = (id, cmd, ok, stage, extra = {}) => {
    const payload = { v: 1, id, cmd, ok, stage, ts: now(), ...extra }
    client.publish(ackTopic, JSON.stringify(payload), { qos: 1, retain: false })
    if (stage === 'done' || stage === 'failed') {
      state.job = null
      push()
    }
    return payload
  }

  const prune = () => {
    const cut = now() - dedupMs
    for (const [k, v] of seen) {
      if (v.at < cut) seen.delete(k)
    }
  }

  const remember = (id, payload) => {
    seen.set(id, { at: now(), ack: payload })
  }

  // DSH 内核句柄；拿不到时给出明确失败原因。
  const core = () => {
    const agents = deps.ctx.get('agents')
    const sessions = deps.ctx.get('sessions')
    if (typeof agents?.create !== 'function' || typeof sessions?.flush !== 'function') {
      return null
    }
    return { agents, sessions }
  }

  const modelSelection = () => {
    try {
      const sel = deps.ctx.get('agentDefaultModel')?.currentSelection?.()
      if (sel?.provider && sel?.model) return { provider: sel.provider, model: sel.model }
    } catch {
      // 选模型失败就走内核默认
    }
    return undefined
  }

  const makeUserMessage = (text) => ({
    id: randomUUID(),
    role: 'user',
    content: [{ type: 'text', text }],
    source: { kind: 'user' },
  })

  // 单个 ask 的生命周期。返回后 ack 一定已经发过。
  async function runAsk(req, cmd, text) {
    const c = core()
    if (!c) {
      remember(req.id, ack(req.id, cmd, false, 'failed', {
        error: 'dsh_unavailable',
        msg: '内核 agents/sessions 服务不可用（版本不兼容？）',
      }))
      return
    }

    const sessionId = `session-ao-${randomUUID()}`
    const job = { id: req.id, cmd, sessionId, startedAt: now() }
    state.job = job
    push()
    ack(req.id, cmd, true, 'accepted', { session_id: sessionId })

    const ctl = { handle: null, agent: null, cancelled: false, finished: false }
    deps.setRuntime(ctl)

    let timer = null
    try {
      const created = await c.agents.create({
        sessionId,
        meta: { cwd: workdir },
        agentOptions: modelSelection(),
      })
      ctl.handle = created
      ctl.agent = created.agent
      const agent = created.agent

      if (ctl.cancelled) {
        agent.cancel({ kind: 'user' })
      }

      await agent.whenIdle()
      if (ctl.cancelled) throw Object.assign(new Error('cancelled'), { code: 'interrupted' })

      const firstSeq = agent.session.seq
      agent.followup(makeUserMessage(text))

      const timeout = new Promise((_, reject) => {
        timer = setTimeout(() => {
          ctl.cancelled = true
          try {
            agent.cancel({ kind: 'user' })
          } catch {
            // 取消失败也照样超时
          }
          reject(Object.assign(new Error('timeout'), { code: 'timeout' }))
        }, maxRuntime)
      })
      timer?.unref?.()
      await Promise.race([agent.whenIdle(), timeout])
      clearTimeout(timer)
      timer = null

      if (ctl.cancelled) throw Object.assign(new Error('interrupted'), { code: 'interrupted' })

      // 0.3.x 用 snapshotEvents()；0.2.x 是 events 数组。两者都兼容。
      const events =
        typeof agent.session.snapshotEvents === 'function'
          ? agent.session.snapshotEvents()
          : (agent.session.events ?? [])
      let result = lastAssistantText(events, firstSeq)
      let truncated = false
      if (bytes(result) > maxResult) {
        result = result.slice(0, maxResult)
        truncated = true
      }

      try {
        await c.sessions.flush(agent.session)
      } catch (e) {
        log(`session flush 失败: ${e.message}`)
      }

      ctl.finished = true
      remember(req.id, ack(req.id, cmd, true, 'done', {
        result: { text: result, session_id: sessionId, truncated },
      }))
    } catch (e) {
      const code = e?.code === 'interrupted' ? 'interrupted' : e?.code === 'timeout' ? 'timeout' : 'dsh_error'
      remember(req.id, ack(req.id, cmd, false, 'failed', {
        error: code,
        msg: String(e?.message ?? e).slice(0, 500),
        session_id: sessionId,
      }))
    } finally {
      clearTimeout(timer)
      if (!ctl.finished) ctl.finished = true
      try {
        await ctl.handle?.dispose?.()
      } catch (e) {
        log(`agent dispose 失败: ${e.message}`)
      }
      deps.setRuntime(null)
    }
  }

  client.on('connect', () => {
    state.connected = true
    state.note = ''
    log(`已连 ${cfg.broker.url}，订阅 ${cmdTopic}`)
    client.subscribe(cmdTopic, { qos: 1 }, (err) => {
      if (err) log(`订阅失败: ${err.message}`)
    })
    client.publish(statusTopic, statusPayload(), { qos: 1, retain: true })
    push()
  })

  client.on('close', () => {
    state.connected = false
    push()
  })

  client.on('error', (e) => {
    log(`mqtt error: ${e.message}`)
  })

  client.on('message', (topic, buf) => {
    if (topic !== cmdTopic) return

    let req
    try {
      req = JSON.parse(buf.toString('utf8'))
    } catch {
      log('非法 JSON，丢弃')
      return
    }
    if (!req || typeof req !== 'object') return

    const id = req.id
    if (typeof id !== 'string' || !id) {
      log('缺 id，丢弃')
      return
    }

    prune()
    const prev = seen.get(id)
    if (prev) {
      // 同 id 重投：重发上一条 ack，不重复执行
      client.publish(ackTopic, JSON.stringify(prev.ack), { qos: 1 })
      return
    }

    const cmd = req.cmd

    // 过期：手机离线一段时间后重连，旧命令不能执行
    const ttl = Number(req.ttl_ms)
    if (Number.isFinite(ttl) && ttl > 0 && Number.isFinite(req.ts) && now() - req.ts > ttl) {
      remember(id, ack(id, cmd, false, 'failed', { error: 'expired', msg: '超过 ttl_ms，未执行' }))
      return
    }

    if (cmd === 'status') {
      remember(
        id,
        ack(id, cmd, true, 'done', { status: JSON.parse(statusPayload()) }),
      )
      return
    }

    if (cmd === 'ask') {
      const text = typeof req.arg === 'string' ? req.arg : ''
      if (!text.trim()) {
        remember(id, ack(id, cmd, false, 'failed', { error: 'bad_arg', msg: 'arg 为空' }))
        return
      }
      if (bytes(text) > maxPrompt) {
        remember(
          id,
          ack(id, cmd, false, 'failed', {
            error: 'too_large',
            msg: `arg > ${maxPrompt}B`,
          }),
        )
        return
      }
      if (state.job) {
        remember(
          id,
          ack(id, cmd, false, 'failed', {
            error: 'busy',
            msg: `已有任务 ${state.job.id}`,
          }),
        )
        return
      }
      remember(id, { v: 1, id, cmd, ok: true, stage: 'accepted', ts: now() })
      runAsk(req, cmd, text).catch((e) => log(`runAsk 未捕获: ${e.message}`))
      return
    }

    if (cmd === 'stop') {
      const rt = deps.getRuntime()
      if (!rt) {
        remember(id, ack(id, cmd, true, 'done', { stopped: false, msg: '当前没有任务' }))
        return
      }
      rt.cancelled = true
      try {
        rt.agent?.cancel?.({ kind: 'user' })
      } catch (e) {
        log(`cancel 失败: ${e.message}`)
      }
      remember(id, ack(id, cmd, true, 'done', { stopped: true }))
      return
    }

    remember(
      id,
      ack(id, cmd, false, 'failed', {
        error: 'unknown_cmd',
        msg: String(cmd ?? ''),
      }),
    )
  })

  return { client, statusTopic, deviceId }
}
