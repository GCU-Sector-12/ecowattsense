// Footer of the landing page. Used by LandingPage.jsx.
import { Leaf } from 'lucide-react'

/**
 * The page footer with the brand and the project line.
 * @returns {JSX.Element} The footer.
 */
export default function LandingFooter() {
  return (
    <footer>
      <div className="footer-inner">
        <strong className="footer-brand">
          <Leaf size={20} className="leaf-icon" aria-hidden="true" />
          EcoWattSense
        </strong>
        <span>Computer Energy Monitoring System</span>
        <span>2026 EcoWattSense. Student project of Group 12.</span>
      </div>
    </footer>
  )
}
