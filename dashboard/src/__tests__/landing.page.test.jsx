// INTEGRATION TEST: the public landing page at "/" (EWS-15), rendered inside the whole App.
// Proves: "/" shows the landing page for everyone without the app shell, its anchors and sections
// match, it has no emoji and uses lucide icons, every dashboard link goes through the route guard,
// the mobile menu and the page title work, and old "/#computers" links still move to their page.
import { act, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { readFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
import App, { PAGES } from '../App.jsx'
import { renderWithMantine } from '../test/render.jsx'
import { createSampleSession, clearSampleSession } from '../auth/sampleSession.js'
import { navigate, redirectOldHash, resolveRoute } from '../usePath.js'

const DASHBOARD = join(dirname(fileURLToPath(import.meta.url)), '..', '..')
const LANDING_TITLE = 'EcoWattSense | Computer Energy Monitoring'
const EMOJI = /\p{Extended_Pictographic}/u

beforeEach(() => clearSampleSession())
afterEach(() => {
  clearSampleSession()
  sessionStorage.clear()
})

/**
 * Reads a text file of the dashboard folder.
 * @param {string} relative - Path inside dashboard/, for example "nginx.conf".
 * @returns {string} The file text.
 */
function readDashboardFile(relative) {
  return readFileSync(join(DASHBOARD, relative), 'utf8')
}

/** @returns {HTMLAnchorElement[]} Every link on the page that is not an in-page anchor. */
function outgoingLinks() {
  const links = [...document.querySelectorAll('a[href]')]
  return links.filter((link) => !link.getAttribute('href').startsWith('#'))
}

it('shows the landing page at "/" without a session and without the app shell', () => {
  renderWithMantine(<App />)
  expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent('See how much energy your computers use.')
  expect(window.location.pathname).toBe('/')
  expect(screen.queryByRole('link', { name: 'Computers' })).toBeNull()
  expect(screen.queryByLabelText('Open dashboard navigation')).toBeNull()
  expect(screen.queryByRole('heading', { name: 'Sign in' })).toBeNull()
})

it('shows the landing page at "/" for a signed-in user too', () => {
  createSampleSession('admin')
  renderWithMantine(<App />)
  expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent('See how much energy your computers use.')
  expect(screen.queryByRole('link', { name: 'Computers' })).toBeNull()
})

it('resolves the empty path to the landing page and does not accept "/landing"', () => {
  const names = Object.keys(PAGES)
  expect(names).toContain('landing')
  expect(resolveRoute('', names)).toEqual({ page: 'landing', menuKey: null })
  expect(resolveRoute('landing', names)).toEqual({ page: 'not-found', menuKey: null })
})

it('has the sections home, features, how-it-works and about, and every anchor reaches one', () => {
  renderWithMantine(<App />)
  const ids = ['home', 'features', 'how-it-works', 'about']
  ids.forEach((id) => expect(document.getElementById(id)).not.toBeNull())
  const anchors = [...document.querySelectorAll('a[href^="#"]')].map((link) => link.getAttribute('href').slice(1))
  expect(anchors.length).toBeGreaterThanOrEqual(5)
  anchors.forEach((id) => expect(document.getElementById(id)).not.toBeNull())
})

it('keeps every text of the static page', () => {
  renderWithMantine(<App />)
  const text = document.body.textContent
  const expected = [
    'COMPUTER ENERGY MONITORING',
    'Find wasted energy.',
    'See what matters at a glance',
    'Device Monitoring',
    'Energy Estimates',
    'Usage History',
    'Find Waste',
    'From computer activity to useful insight',
    'Energy monitoring for a greener workplace.',
    'Monitor. Estimate. Understand.',
    'See your computers in one place.',
    'Computer Energy Monitoring System',
    '2026 EcoWattSense. Student project of Group 12.',
  ]
  expected.forEach((part) => expect(text).toContain(part))
})

it('has no emoji in its text', () => {
  renderWithMantine(<App />)
  expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent('Find wasted energy.')
  expect(document.body.textContent).not.toMatch(EMOJI)
})

it('draws the logo, the four feature cards and the about visual with lucide icons', () => {
  renderWithMantine(<App />)
  const logo = document.querySelector('header a svg')
  expect(logo).toHaveClass('lucide-leaf')
  const cards = [...document.querySelectorAll('#features article')]
  expect(cards).toHaveLength(4)
  const names = ['lucide-monitor', 'lucide-chart-column', 'lucide-file-text', 'lucide-scan-search']
  cards.forEach((card, index) => expect(card.querySelector('svg')).toHaveClass('lucide', names[index]))
  expect(document.querySelector('#about svg')).toHaveClass('lucide-leaf')
  expect(document.querySelector('footer svg')).toHaveClass('lucide-leaf')
})

it('sends every link that opens the dashboard to /dashboard', () => {
  renderWithMantine(<App />)
  const hrefs = outgoingLinks().map((link) => link.getAttribute('href'))
  expect(hrefs.length).toBeGreaterThanOrEqual(9)
  expect(hrefs.every((href) => href === '/dashboard')).toBe(true)
})

it('a visitor without a session who opens the dashboard goes to /login and returns to /dashboard', async () => {
  renderWithMantine(<App />)
  await userEvent.click(screen.getByRole('link', { name: 'Open Dashboard' }))
  expect(window.location.pathname).toBe('/login')
  expect(sessionStorage.getItem('ews-return-route')).toBe('/dashboard')
})

it('a signed-in user who opens the dashboard goes straight to it', async () => {
  createSampleSession('admin')
  renderWithMantine(<App />)
  await userEvent.click(screen.getByRole('link', { name: 'Open Dashboard' }))
  expect(window.location.pathname).toBe('/dashboard')
  expect(await screen.findByRole('heading', { name: 'Welcome to EcoWattSense!' })).toBeInTheDocument()
})

it('the menu button opens and closes the navigation, and a nav link closes it', async () => {
  renderWithMantine(<App />)
  const button = screen.getByRole('button', { name: 'Open menu' })
  const nav = document.querySelector('header nav')
  expect(button).toHaveAttribute('aria-expanded', 'false')
  expect(nav).not.toHaveClass('mobile-open')
  await userEvent.click(button)
  expect(button).toHaveAttribute('aria-expanded', 'true')
  expect(nav).toHaveClass('mobile-open')
  await userEvent.click(screen.getByRole('link', { name: 'Features' }))
  expect(nav).not.toHaveClass('mobile-open')
})

it('sets the page title on the landing page and restores it when leaving', () => {
  document.title = 'EcoWattSense'
  createSampleSession('admin')
  renderWithMantine(<App />)
  expect(document.title).toBe(LANDING_TITLE)
  act(() => navigate('/settings'))
  expect(document.title).toBe('EcoWattSense')
})

it('moves an old "/#computers" address to /computers but leaves the landing anchors alone', () => {
  window.history.replaceState(null, '', '/#computers')
  redirectOldHash()
  expect(window.location.pathname).toBe('/computers')
  window.history.replaceState(null, '', '/#features')
  redirectOldHash()
  expect(window.location.pathname).toBe('/')
  expect(window.location.hash).toBe('#features')
})

it('nginx has no "location = /" block, so "/" uses the single page app fallback', () => {
  const conf = readDashboardFile('nginx.conf')
  expect(conf).not.toMatch(/location = \/ \{/)
  expect(conf).toMatch(/location \/ \{[^}]*try_files \$uri \/index\.html;/)
  expect(conf).toMatch(/location \/legacy-demo\/ \{/)
})

/**
 * Lists the selectors of the landing style sheet, one string per selector.
 * @returns {string[]} Selectors without comments and without at-rule heads.
 */
function landingSelectors() {
  const css = readDashboardFile('src/pages/LandingPage.css').replace(/\/\*[\s\S]*?\*\//g, '')
  const heads = [...css.matchAll(/([^{}]+)\{/g)].map((match) => match[1].trim())
  const rules = heads.filter((head) => !head.startsWith('@'))
  return rules.flatMap((head) => head.split(',').map((selector) => selector.trim()))
}

it('every selector of the landing style sheet starts with the root class .ews-landing', () => {
  const selectors = landingSelectors()
  expect(selectors.length).toBeGreaterThan(40)
  const loose = selectors.filter((selector) => !selector.startsWith('.ews-landing'))
  expect(loose).toEqual([])
})

it('the hero image stays the shared file under /legacy-demo/', () => {
  const css = readDashboardFile('src/pages/LandingPage.css')
  expect(css).toContain("url('/legacy-demo/EcoWattSenseBg1.png')")
})

/**
 * Returns the declarations of the first rule with this exact selector in the landing style sheet.
 * @param {string} selector - Selector as written in the file, for example ".ews-landing .navbar".
 * @returns {string} The text between the braces, or an empty string when the rule is missing.
 */
function ruleBody(selector) {
  const css = readDashboardFile('src/pages/LandingPage.css').replace(/\/\*[\s\S]*?\*\//g, '')
  const escaped = selector.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
  const match = css.match(new RegExp(`(?:^|[}\\s])${escaped}\\s*\\{([^}]*)\\}`))
  return match ? match[1] : ''
}

it('the menu bar stays at the top while the page scrolls, above the sections', () => {
  const body = ruleBody('.ews-landing .navbar')
  expect(body).toMatch(/position:\s*(sticky|fixed)/)
  expect(body).toMatch(/top:\s*0\b/)
  expect(body).toMatch(/z-index:\s*\d+/)
})

it('the menu bar is not made static or relative again in the phone layout', () => {
  const css = readDashboardFile('src/pages/LandingPage.css')
  expect(css).not.toMatch(/\.navbar\s*\{[^}]*position:\s*(relative|static)/)
})

it('the menu bar has the colour of the dashboard sidebar', () => {
  expect(ruleBody('.ews-landing .navbar')).toMatch(/background:\s*var\(--ews-green-900/)
})

it('the menu bar links and the brand use the light text colour of the sidebar', () => {
  expect(ruleBody('.ews-landing .navbar')).toContain('var(--ews-text-on-dark')
  expect(ruleBody('.ews-landing .navbar nav a:not(.btn):hover')).toContain('var(--ews-green-700')
})

it('the sections keep a scroll offset so a bar anchor does not hide their start', () => {
  expect(ruleBody('.ews-landing section[id]')).toMatch(/scroll-margin-top:\s*\d+px/)
})

/**
 * Reads the landing style sheet without comments.
 * @returns {string} The CSS text.
 */
function landingCss() {
  return readDashboardFile('src/pages/LandingPage.css').replace(/\/\*[\s\S]*?\*\//g, '')
}

/**
 * Returns the declarations of the first rule whose selector list holds this selector.
 * Unlike ruleBody it also finds a selector that is one item of a grouped rule.
 * @param {string} css - CSS text without comments and without at-rule blocks.
 * @param {string} selector - One selector, for example ".ews-landing a:focus-visible".
 * @returns {string} The text between the braces, or an empty string when no rule has it.
 */
function groupedRuleBody(css, selector) {
  const rules = [...css.matchAll(/([^{}]+)\{([^}]*)\}/g)]
  const found = rules.find((rule) => rule[1].split(',').map((item) => item.trim()).includes(selector))
  return found ? found[2] : ''
}

/**
 * Returns the inside of one max-width block of the landing style sheet.
 * @param {number} width - The max-width of the block in px, for example 800.
 * @returns {string} The rules between the braces, or an empty string when there is no such block.
 */
function mediaBlock(width) {
  const match = landingCss().match(new RegExp(`@media \\(max-width: ${width}px\\) \\{((?:[^{}]*\\{[^}]*\\})*)\\s*\\}`))
  return match ? match[1] : ''
}

// The menu row needs about 690 px inside the bar (88 % of the viewport), so it fits from about
// 784 px. The phone menu must start at a width that is not below this limit.
const ROW_FITS_FROM = 784
const PHONE_MENU_WIDTH = 800
const NAV_RULES = [
  '.ews-landing .navbar nav a:not(.btn)',
  '.ews-landing .mobile-menu-btn',
  '.ews-landing .navbar nav',
  '.ews-landing .navbar nav.mobile-open',
  '.ews-landing .navbar nav a',
]

/**
 * Returns the inside of the phone menu block of the landing style sheet.
 * @returns {string} The rules between the braces of "@media (max-width: 800px)".
 */
function phoneBlock() {
  return mediaBlock(PHONE_MENU_WIDTH)
}

/**
 * Lists every max-width of an @media block of the landing style sheet.
 * @returns {number[]} The widths in px.
 */
function mediaWidths() {
  return [...landingCss().matchAll(/@media \(max-width: (\d+)px\)/g)].map((match) => Number(match[1]))
}

/**
 * Returns the landing style sheet without any @media block.
 * @returns {string} The top level rules.
 */
function topLevelCss() {
  return landingCss().replace(/@media[^{]*\{(?:[^{}]*\{[^}]*\})*\s*\}/g, '')
}

// What the dashboard draws for keyboard focus (verified in the sources):
// Sidebar.module.css .link:focus-visible = 2px solid var(--ews-leaf), offset -2px (dark sidebar);
// Mantine .mantine-focus-auto:focus-visible = 2px solid var(--mantine-primary-color-filled),
// offset 2px (buttons and anchors on light pages; the primary colour is ews shade 6).
const DARK_FOCUS_GROUPS = [
  '.ews-landing .navbar a',
  '.ews-landing .navbar button',
  '.ews-landing .hero a',
  '.ews-landing .landing-cta a',
  '.ews-landing footer a',
]
// The white button of the closing call to action sits on the dark card, so its ring lies outside
// the button (offset 2px, leaf on #0b4030 is 4.5:1). Inside, the ring would lie on white (2.61:1).
const OUTSIDE_RING_GROUPS = ['.ews-landing .landing-cta a']
const LIGHT_FOCUS_GROUPS = ['.ews-landing a', '.ews-landing button']

/**
 * Returns the declarations of the :focus-visible rule of a selector group.
 * @param {string} group - Selector without the pseudo class, for example ".ews-landing a".
 * @returns {string} The declarations, or an empty string when the rule is missing.
 */
function focusBody(group) {
  return groupedRuleBody(topLevelCss(), `${group}:focus-visible`)
}

/**
 * Checks that a group has the focus ring of the dark sidebar.
 * @param {string} group - Selector group on a dark background.
 * @returns {void}
 */
function expectDarkRing(group) {
  expect(focusBody(group)).toMatch(/outline:\s*2px solid var\(--ews-leaf/)
  const offset = OUTSIDE_RING_GROUPS.includes(group) ? '2px' : '-2px'
  expect(focusBody(group)).toMatch(new RegExp(`outline-offset:\\s*${offset}\\s*;`))
}

/**
 * Checks that a group has the focus ring of Mantine buttons.
 * @param {string} group - Selector group on a light background.
 * @returns {void}
 */
function expectLightRing(group) {
  expect(focusBody(group)).toMatch(/outline:\s*2px solid var\(--mantine-primary-color-filled/)
  expect(focusBody(group)).toMatch(/outline-offset:\s*2px/)
}

/**
 * Checks that a focus rule holds no colour value of its own (only var() references).
 * @param {string} group - Selector group.
 * @returns {void}
 */
function expectNoOwnColour(group) {
  expect(focusBody(group).replace(/var\([^)]*\)/g, '')).not.toMatch(/#[0-9a-f]{3,8}|rgb/i)
}

it('every link and button of the landing page has a :focus-visible rule with an outline', () => {
  const groups = [...DARK_FOCUS_GROUPS, ...LIGHT_FOCUS_GROUPS]
  groups.forEach((group) => expect(focusBody(group)).toMatch(/outline:\s*2px solid/))
})

it('no landing focus style reacts to a mouse click, only to :focus-visible', () => {
  const css = landingCss()
  expect(css).not.toMatch(/:focus\s*[,{]/)
  expect(css).not.toMatch(/:focus-within/)
})

it('on dark backgrounds the focus ring is the dashboard sidebar ring, leaf green inside the edge', () => {
  DARK_FOCUS_GROUPS.forEach(expectDarkRing)
})

it('on light backgrounds the focus ring is the dashboard button ring of Mantine', () => {
  LIGHT_FOCUS_GROUPS.forEach(expectLightRing)
})

it('the focus rules add no colour of their own', () => {
  const groups = [...DARK_FOCUS_GROUPS, ...LIGHT_FOCUS_GROUPS]
  groups.forEach(expectNoOwnColour)
})

/**
 * Reads one property from a block of declarations.
 * @param {string} body - Declarations, for example "color: red; gap: 4px".
 * @param {string} property - Property name.
 * @returns {string} The value without the semicolon, or an empty string when it is not set.
 */
function declared(body, property) {
  const match = body.match(new RegExp(`(?:^|[;\\s])${property}:\\s*([^;]+)`))
  return match ? match[1].trim() : ''
}

/**
 * Reads the value a property has in the phone layout: the value of the rule in the phone block
 * when it sets the property, else the value of the rule at the top level.
 * @param {string} selector - Selector of the rule.
 * @param {string} property - Property name.
 * @returns {string} The value, or an empty string when neither rule sets it.
 */
function phoneValue(selector, property) {
  const inPhone = declared(groupedRuleBody(phoneBlock(), selector), property)
  return inPhone || declared(groupedRuleBody(topLevelCss(), selector), property)
}

it('the bar links keep the old row width: the gap plus both paddings equal the old 28px spacing', () => {
  const gap = parseInt(declared(ruleBody('.ews-landing .navbar nav'), 'gap'), 10)
  const padding = declared(ruleBody('.ews-landing .navbar nav a:not(.btn)'), 'padding')
  const sideRoom = parseInt(padding.split(/\s+/)[1], 10)
  expect(gap + 2 * sideRoom).toBe(28)
})

it('the bar link texts do not wrap, so the row cannot break between 784 and 920 px', () => {
  expect(declared(ruleBody('.ews-landing .navbar nav a'), 'white-space')).toBe('nowrap')
})

it('in the phone layout the menu drops down in the sidebar colour with a green700 edge', () => {
  const block = phoneBlock()
  expect(block).not.toBe('')
  const nav = groupedRuleBody(block, '.ews-landing .navbar nav')
  expect(declared(nav, 'background')).toContain('var(--ews-green-900')
  expect(declared(nav, 'border')).toContain('var(--ews-green-700')
})

it('in the phone layout the menu button is shown and has the light text colour', () => {
  expect(phoneValue('.ews-landing .mobile-menu-btn', 'display')).toBe('block')
  expect(phoneValue('.ews-landing .mobile-menu-btn', 'color')).toContain('var(--ews-text-on-dark')
})

it('in the phone layout the Sign in button has the green700 background and the light text colour', () => {
  expect(phoneValue('.ews-landing .navbar .btn', 'background')).toContain('var(--ews-green-700')
  expect(phoneValue('.ews-landing .navbar .btn', 'color')).toContain('var(--ews-text-on-dark')
})

it('the phone menu starts at 800px, not below the width where the menu row stops fitting', () => {
  expect(PHONE_MENU_WIDTH).toBeGreaterThanOrEqual(ROW_FITS_FROM)
  expect(mediaWidths()).toContain(PHONE_MENU_WIDTH)
  NAV_RULES.forEach((selector) => expect(groupedRuleBody(mediaBlock(PHONE_MENU_WIDTH), selector)).not.toBe(''))
})

it('no max-width block below the phone menu one holds a nav rule, so the row never overflows', () => {
  const lower = mediaWidths().filter((width) => width < PHONE_MENU_WIDTH)
  lower.forEach((width) => NAV_RULES.forEach((selector) => expect(groupedRuleBody(mediaBlock(width), selector)).toBe('')))
  const between = mediaWidths().filter((width) => width > ROW_FITS_FROM && width < PHONE_MENU_WIDTH)
  expect(between).toEqual([])
})

// Hover and focus of the landing buttons follow the dashboard (Mantine 9, verified in
// node_modules/@mantine/core/styles.css): a filled button takes --mantine-primary-color-filled-hover
// (line 3616), the outline and default variants take a light tint (--mantine-color-default-hover),
// and the keyboard ring lies outside the button with a 2px offset (.mantine-focus-auto, line 588).
const HOVER_RULES = [
  { selector: '.ews-landing .btn:hover', variable: '--mantine-primary-color-filled-hover' },
  { selector: '.ews-landing .secondary:hover', variable: '--mantine-color-white' },
  { selector: '.ews-landing .cta-light:hover', variable: '--mantine-color-gray-0' },
  { selector: '.ews-landing .navbar .btn:hover', variable: '--ews-green-700' },
]
const OUTSIDE_LEAF_RING_GROUPS = ['.ews-landing .hero a.btn', '.ews-landing .navbar a.btn', '.ews-landing .landing-cta a']

/**
 * Returns the declarations of the :hover rule with this exact selector.
 * @param {string} selector - Full selector, for example ".ews-landing .btn:hover".
 * @returns {string} The declarations, or an empty string when the rule is missing.
 */
function hoverBody(selector) {
  return groupedRuleBody(topLevelCss(), selector)
}

it('every landing .btn group changes its background on :hover with the expected variable', () => {
  HOVER_RULES.forEach(({ selector, variable }) => {
    expect(hoverBody(selector)).toMatch(/background(-color)?:/)
    expect(hoverBody(selector)).toContain(`var(${variable}`)
  })
})

// The base of a filled landing button is the dashboard filled colour (ews[6]), so the Mantine hover
// colour (ews[7]) is a visible step. A base of #0e4f3a gave a contrast of about 1.03:1 to the hover.
it('the base of the filled landing button is the dashboard filled colour, so the hover is a visible step', () => {
  const base = hoverBody('.ews-landing .btn')
  expect(declared(base, 'background')).toContain('var(--mantine-primary-color-filled,')
  expect(base).not.toMatch(/#0e4f3a/i)
})

it('the hover rules of the landing buttons add no colour of their own', () => {
  HOVER_RULES.forEach(({ selector }) => {
    expect(hoverBody(selector)).not.toBe('')
    expect(hoverBody(selector).replace(/var\([^)]*\)/g, '')).not.toMatch(/#[0-9a-f]{3,8}|rgba?\(|hsla?\(/i)
  })
})

it('the hero, bar and call to action buttons show the leaf ring outside the button', () => {
  OUTSIDE_LEAF_RING_GROUPS.forEach((group) => {
    expect(focusBody(group)).toMatch(/outline:\s*2px solid var\(--ews-leaf/)
    expect(focusBody(group)).toMatch(/outline-offset:\s*2px\s*;/)
    expectNoOwnColour(group)
  })
})

it('the hero text links that are not buttons keep the ring inside the edge', () => {
  expect(focusBody('.ews-landing .hero a')).toMatch(/outline-offset:\s*-2px\s*;/)
})

it('every new hover and focus selector starts with .ews-landing', () => {
  const selectors = [...HOVER_RULES.map((rule) => rule.selector), ...OUTSIDE_LEAF_RING_GROUPS.map((group) => `${group}:focus-visible`)]
  selectors.forEach((selector) => expect(selector.startsWith('.ews-landing')).toBe(true))
  const all = landingSelectors()
  selectors.forEach((selector) => expect(all).toContain(selector))
})

// The hero shows a preview that looks like the Windows client window (EWS-15). The labels, colours
// and sizes come from client/windows/EcoWattSense.Client.Gui/MainWindow.xaml.
const CLIENT_PREVIEW_LABEL = 'EcoWattSense Windows client, example data'
const CLIENT_LABELS = [
  'Computer Energy Monitor',
  'Save Energy,',
  'A Greener Tomorrow',
  "Your computer's activity and monitoring status.",
  'User activity',
  'Based on mouse and keyboard inactivity',
  'CPU usage',
  'Time since last input',
  'No input does not always mean wasted energy.',
  'Power source',
  'Reports',
  'Example data',
]

/** @returns {HTMLElement} The Windows client preview of the hero. */
function clientPreview() {
  return screen.getByRole('img', { name: CLIENT_PREVIEW_LABEL })
}

it('no longer shows the old "Today at a glance" card of the hero', () => {
  renderWithMantine(<App />)
  const text = document.body.textContent
  expect(text).not.toContain('Today at a glance')
  expect(text).not.toContain('4.8 kWh')
  expect(document.querySelector('.hero-dashboard-preview')).toBeNull()
})

it('the hero preview has the labels of the Windows client window', () => {
  renderWithMantine(<App />)
  const text = clientPreview().textContent
  CLIENT_LABELS.forEach((label) => expect(text).toContain(label))
  expect(text).toContain('EcoWattSense')
  expect(text.match(/This computer/g)).toHaveLength(2)
  expect(text).not.toContain('Settings')
  expect(text).not.toContain('Developer')
})

it('the window title bar has the minimise, maximise and close glyphs as lucide icons', () => {
  renderWithMantine(<App />)
  const bar = clientPreview().querySelector('.client-titlebar')
  expect(bar.querySelector('svg.lucide-minus')).not.toBeNull()
  expect(bar.querySelector('svg.lucide-square')).not.toBeNull()
  expect(bar.querySelector('svg.lucide-x')).not.toBeNull()
})

it('the preview shows example values and no live claim', () => {
  renderWithMantine(<App />)
  const text = clientPreview().textContent
  ;['Active', '8.0%', '12 seconds', 'Mains'].forEach((value) => expect(text).toContain(value))
  expect(text).not.toMatch(/live/i)
})

it('the Reports card shows only what the real client shows', () => {
  renderWithMantine(<App />)
  const text = clientPreview().textContent
  expect(text).toContain('Last saved: not yet connected')
  expect(text).toContain('Last accepted by server: not yet connected')
  expect(text).toContain('Monitoring is running. Report status fields are not yet connected.')
  expect(text).not.toContain('min ago')
})

it('the preview sidebar has no Settings item', () => {
  renderWithMantine(<App />)
  expect(clientPreview().querySelector('.client-nav').textContent).toBe('This computer')
})

it('the client cards are one column on a phone', () => {
  const body = groupedRuleBody(mediaBlock(700), '.ews-landing .client-grid')
  expect(declared(body, 'grid-template-columns')).toBe('1fr')
})

it('is one image for assistive tools and hides its inner texts', () => {
  renderWithMantine(<App />)
  const preview = clientPreview()
  expect(preview).toHaveAttribute('role', 'img')
  const inner = preview.firstElementChild
  expect(inner).toHaveAttribute('aria-hidden', 'true')
  expect(preview.children).toHaveLength(1)
  expect(screen.queryByRole('heading', { name: 'This computer' })).toBeNull()
})

it('comes after the hero buttons and the mini stats in the page order', () => {
  renderWithMantine(<App />)
  const buttons = document.querySelector('#home .hero-buttons')
  const stats = document.querySelector('#home .hero-mini-stats')
  const after = Node.DOCUMENT_POSITION_FOLLOWING
  expect(buttons.compareDocumentPosition(clientPreview()) & after).toBeTruthy()
  expect(stats.compareDocumentPosition(clientPreview()) & after).toBeTruthy()
})

it('has no emoji inside the client window preview', () => {
  renderWithMantine(<App />)
  expect(clientPreview().textContent).not.toMatch(EMOJI)
})

it('the sidebar of the client window has the client background #123C32', () => {
  expect(ruleBody('.ews-landing .client-sidebar')).toMatch(/background:\s*#123c32/i)
  expect(ruleBody('.ews-landing .client-window')).toContain('Segoe UI')
})

it('the client window cards use the client card colours and radius', () => {
  const body = ruleBody('.ews-landing .client-card')
  expect(body).toMatch(/border-radius:\s*16px/)
  expect(body).toMatch(/padding:\s*22px/)
  expect(ruleBody('.ews-landing .client-content')).toMatch(/background:\s*#f5f7fa/i)
})

it('the client window styles are in the landing style sheet and every selector starts with .ews-landing', () => {
  const selectors = landingSelectors()
  expect(selectors).toContain('.ews-landing .client-window')
  expect(selectors).toContain('.ews-landing .client-sidebar')
  expect(selectors.filter((selector) => !selector.startsWith('.ews-landing'))).toEqual([])
  expect(selectors.filter((selector) => selector.includes('hero-dashboard-preview') || selector.includes('.preview-'))).toEqual([])
})

it('the hero is one column that starts at the top, so the texts sit higher', () => {
  const body = ruleBody('.ews-landing .hero-enhanced')
  expect(declared(body, 'grid-template-columns')).toBe('1fr')
  expect(declared(body, 'align-content')).toBe('start')
  expect(declared(body, 'padding')).toMatch(/^4\dpx/)
})

it('the client window is at most 900px wide and shrinks on a phone', () => {
  expect(declared(ruleBody('.ews-landing .client-window'), 'width')).toBe('min(900px, 100%)')
  expect(groupedRuleBody(mediaBlock(700), '.ews-landing .client-window')).not.toBe('')
})
