// STATIC TEST: checks the files around the site root "/" and the old static landing page (EWS-15).
// Proves: nginx hands "/" to the React app (no block of its own), the old static page in /legacy-demo/ is still
// complete and leads to the real "/login", and the dashboard app never links to the start address "/" for its own home.
// The React landing page itself is tested in landing.page.test.jsx.
import { readFileSync, readdirSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const DASHBOARD = join(dirname(fileURLToPath(import.meta.url)), '..', '..')
const SRC = join(DASHBOARD, 'src')

/**
 * Reads a text file of the dashboard folder.
 * @param {string} relative - Path inside dashboard/, for example "nginx.conf".
 * @returns {string} The file text.
 * @throws {Error} If the file does not exist.
 */
function readDashboardFile(relative) {
  return readFileSync(join(DASHBOARD, relative), 'utf8')
}

/**
 * Lists the app source files that are not tests, below a folder.
 * @param {string} folder - Absolute folder path.
 * @returns {string[]} Absolute paths of the .js and .jsx files.
 */
function sourceFiles(folder) {
  const entries = readdirSync(folder, { withFileTypes: true })
  const files = entries.flatMap((entry) => entryFiles(folder, entry))
  return files.filter((file) => /\.jsx?$/.test(file) && !/\.test\.jsx?$/.test(file))
}

/**
 * Gives the files of one folder entry: itself, or everything below it when it is a folder.
 * @param {string} folder - The folder that holds the entry.
 * @param {import('node:fs').Dirent} entry - The entry.
 * @returns {string[]} Absolute file paths.
 */
function entryFiles(folder, entry) {
  const path = join(folder, entry.name)
  if (entry.name === '__tests__' || entry.name === 'test') return []
  return entry.isDirectory() ? sourceFiles(path) : [path]
}

it('nginx has no block for the exact root "/": the single page app fallback serves the React landing page', () => {
  const conf = readDashboardFile('nginx.conf')
  expect(conf).not.toMatch(/location = \/ \{/)
  expect(conf).toMatch(/location \/ \{[^}]*try_files \$uri \/index\.html;/)
})

it('the landing page has no relative src or href, so it works at "/" and at /legacy-demo/', () => {
  const html = readDashboardFile('public/legacy-demo/index.html')
  const values = [...html.matchAll(/\s(?:src|href)="([^"]*)"/g)].map((match) => match[1])
  const relative = values.filter((value) => !/^(\/|#|http|data:|mailto:)/.test(value))
  expect(values.length).toBeGreaterThan(0)
  expect(relative).toEqual([])
})

it('nginx keeps the single page app fallback for every other path', () => {
  const conf = readDashboardFile('nginx.conf')
  expect(conf).toMatch(/location \/ \{[^}]*try_files \$uri \/index\.html;/)
})

it('the landing page has no link to login.html or register.html', () => {
  const html = readDashboardFile('public/legacy-demo/index.html')
  expect(html).not.toMatch(/href="(login|register)\.html"/)
})

it('the landing page login links lead to /login', () => {
  const html = readDashboardFile('public/legacy-demo/index.html')
  const logins = html.match(/href="\/login"/g) ?? []
  expect(logins.length).toBeGreaterThanOrEqual(8)
})

it('the landing page keeps its in-page anchors and its style sheet', () => {
  const html = readDashboardFile('public/legacy-demo/index.html')
  expect(html).toContain('href="#features"')
  expect(html).toContain('href="/legacy-demo/style.css"')
})

// The one allowed link to "/": the "Back to home" link of the login page, which opens the public landing page.
const LOGIN_PAGE = join(SRC, 'pages', 'LoginPage.jsx')

it('no app source links or navigates to the start address "/" as the dashboard home', () => {
  const pattern = /href=["'{`]\/["'}`]|navigate\(\s*['"`]\/['"`]|to=["']\/["']/
  const others = sourceFiles(SRC).filter((file) => file !== LOGIN_PAGE)
  const offenders = others.filter((file) => pattern.test(readFileSync(file, 'utf8')))
  expect(offenders).toEqual([])
})

it('the login page has exactly one link to "/", the Back to home link', () => {
  const links = readFileSync(LOGIN_PAGE, 'utf8').match(/href=["'{`]\/["'}`]/g) ?? []
  expect(links).toHaveLength(1)
})

/**
 * Cuts every HTML comment out of a page, so a check sees only what the browser shows.
 * @param {string} html - The page text.
 * @returns {string} The page text without comments.
 */
function withoutComments(html) {
  return html.replace(/<!--[\s\S]*?(-->|$)/g, '')
}

it('the landing page hides no content inside an HTML comment', () => {
  const html = readDashboardFile('public/legacy-demo/index.html')
  expect(html).not.toContain('<!--')
  expect(html).not.toContain('-->')
})

it('the landing page shows the hero dashboard preview outside comments', () => {
  const html = withoutComments(readDashboardFile('public/legacy-demo/index.html'))
  expect(html).toContain('class="hero-dashboard-preview"')
})

it.each(['features', 'how-it-works', 'about'])('the landing page shows the section id "%s" outside comments', (id) => {
  const html = withoutComments(readDashboardFile('public/legacy-demo/index.html'))
  expect(html).toContain(`id="${id}"`)
})

it('every in-page anchor of the landing page has a target id that is not commented out', () => {
  const html = withoutComments(readDashboardFile('public/legacy-demo/index.html'))
  const anchors = [...html.matchAll(/href="#([^"]+)"/g)].map((match) => match[1])
  const missing = anchors.filter((id) => !html.includes(`id="${id}"`))
  expect(anchors.length).toBeGreaterThan(0)
  expect(missing).toEqual([])
})

const REMOVED_FALSE_CLAIMS = ['● Live', '824 W', '77 W', 'Get Started', 'Smarter', 'Live monitoring', 'live readings']

it.each(REMOVED_FALSE_CLAIMS)('the landing page no longer contains the false claim "%s"', (claim) => {
  const html = readDashboardFile('public/legacy-demo/index.html')
  expect(html).not.toContain(claim)
})
