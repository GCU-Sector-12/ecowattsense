// Hero of the landing page: the headline, the two buttons and the example dashboard preview.
// Used by LandingPage.jsx. The numbers in the preview are example data, as the page says.
import DashboardLink from './DashboardLink.jsx'

const MINI_STATS = [
  { title: 'Current', text: 'computer states' },
  { title: 'Estimated', text: 'energy, cost and CO2' },
  { title: 'Simple', text: 'history by day' },
]

const PREVIEW_STATES = [
  { label: 'Active', count: 12 },
  { label: 'Idle', count: 5 },
  { label: 'Unused', count: 3 },
]

// Height of each bar of the example chart, in percent.
const PREVIEW_BARS = [38, 55, 47, 72, 61, 82, 67, 89, 76]

/**
 * One small fact under the hero buttons.
 * @param {{title: string, text: string}} props - The bold word and the line under it.
 * @returns {JSX.Element} The fact.
 */
function MiniStat({ title, text }) {
  return (
    <div>
      <strong>{title}</strong>
      <span>{text}</span>
    </div>
  )
}

/**
 * One count box of the preview.
 * @param {{label: string, count: number}} props - State name and number of computers.
 * @returns {JSX.Element} The box.
 */
function PreviewState({ label, count }) {
  return (
    <div>
      <span>{label}</span>
      <strong>{count}</strong>
    </div>
  )
}

/**
 * The example dashboard shown beside the headline.
 * @returns {JSX.Element} The preview card.
 */
function DashboardPreview() {
  return (
    <div className="hero-dashboard-preview" aria-label="EcoWattSense dashboard example">
      <div className="preview-top">
        <div>
          <small>ENERGY OVERVIEW</small>
          <h3>Today at a glance</h3>
        </div>
        <span className="preview-live">Example data</span>
      </div>

      <div className="preview-stats">
        {PREVIEW_STATES.map((state) => <PreviewState key={state.label} {...state} />)}
      </div>

      <div className="preview-chart">
        <div className="preview-chart-label">
          <span>Estimated energy today</span>
          <strong>4.8 kWh</strong>
        </div>
        <div className="preview-bars">
          {PREVIEW_BARS.map((height, index) => <i key={index} style={{ height: `${height}%` }} />)}
        </div>
      </div>

      <div className="preview-device-row">
        <span>PC-07</span>
        <span className="status active-status">Active</span>
        <strong>Last seen 2 min ago</strong>
      </div>
    </div>
  )
}

/**
 * The first section of the landing page (anchor #home).
 * @returns {JSX.Element} The hero section.
 */
export default function LandingHero() {
  return (
    <section className="hero hero-enhanced" id="home">
      <div className="hero-bg-grid" />

      <div className="hero-content hero-copy">
        <span className="tag">COMPUTER ENERGY MONITORING</span>

        <h1>
          See how much energy your computers use.<br />
          <span>Find wasted energy.</span>
        </h1>

        <p>
          EcoWattSense shows which computers are active, idle or unused.
          It also shows estimated energy, cost and CO2. All in one dashboard.
        </p>

        <div className="hero-buttons">
          <DashboardLink className="btn hero-primary">Open Dashboard</DashboardLink>
          <a href="#features" className="btn secondary">Explore Features</a>
        </div>

        <div className="hero-mini-stats">
          {MINI_STATS.map((stat) => <MiniStat key={stat.title} {...stat} />)}
        </div>
      </div>

      <DashboardPreview />
    </section>
  )
}
