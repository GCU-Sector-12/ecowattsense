// Hero of the landing page: the headline, the two buttons, the mini facts and, under them, a
// picture of the Windows client window. Used by LandingPage.jsx. The values in the picture are example data.
import DashboardLink from './DashboardLink.jsx'
import ClientWindowPreview from './ClientWindowPreview.jsx'

const MINI_STATS = [
  { title: 'Current', text: 'computer states' },
  { title: 'Estimated', text: 'energy, cost and CO2' },
  { title: 'Simple', text: 'history by day' },
]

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

      <ClientWindowPreview />
    </section>
  )
}
