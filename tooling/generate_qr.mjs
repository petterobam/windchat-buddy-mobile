#!/usr/bin/env node
import { createRequire } from 'node:module'
import { writeFile } from 'node:fs/promises'

const [url, output] = process.argv.slice(2)
if (!url || !output) {
  console.error('usage: generate_qr.mjs <url> <output.png>')
  process.exit(2)
}
const require = createRequire(import.meta.url)
const modulePath = process.env.MOBILE_QRCODE_MODULE || 'qrcode'
const QRCode = require(modulePath)
await QRCode.toFile(output, url, {
  type: 'png',
  width: 768,
  margin: 3,
  errorCorrectionLevel: 'H',
  color: { dark: '#101820', light: '#ffffff' },
})
