/**
 * Zooms the page open in agent-browser to twice its size with a pinch, over
 * the browser's DevTools connection (agent-browser itself has no pinch), and
 * prints the zoom and whether the Agda panel is collapsed. Only a page in
 * phone emulation zooms; that ends, and the zoom with it, when this exits.
 *
 * Usage: node scripts/pinch-page.mjs <cdp url> <page origin>
 */
const [, , cdpUrl, origin] = process.argv

const socket = new WebSocket(cdpUrl)
await new Promise((resolve, reject) => {
  socket.onopen = resolve
  socket.onerror = () => reject(new Error(`cannot connect to ${cdpUrl}`))
})

let lastId = 0
const pending = new Map()
socket.onmessage = event => {
  const { id, result, error } = JSON.parse(event.data)
  if (!pending.has(id)) return
  const { resolve, reject } = pending.get(id)
  pending.delete(id)
  if (error) reject(new Error(error.message))
  else resolve(result)
}
const send = (method, params = {}, sessionId = undefined) => new Promise((resolve, reject) => {
  pending.set(++lastId, { resolve, reject })
  socket.send(JSON.stringify({ id: lastId, method, params, sessionId }))
})

const { targetInfos } = await send('Target.getTargets')
const page = targetInfos.find(target => target.type === 'page' && target.url.startsWith(origin))
if (!page) throw new Error(`no page of ${origin} is open`)
const { sessionId } = await send('Target.attachToTarget', { targetId: page.targetId, flatten: true })
await send('Emulation.setDeviceMetricsOverride', { width: 390, height: 844, deviceScaleFactor: 2, mobile: true }, sessionId)
await send('Input.synthesizePinchGesture', { x: 195, y: 300, scaleFactor: 2 }, sessionId)
await new Promise(resolve => setTimeout(resolve, 500))
const { result } = await send('Runtime.evaluate', {
  expression: `JSON.stringify({ scale: visualViewport.scale, collapsed: Boolean(document.querySelector('.mobile-split.collapsed')) })`,
  returnByValue: true,
}, sessionId)
console.log(result.value)
socket.close()
