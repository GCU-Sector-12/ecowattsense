// A link on the landing page that opens the dashboard. Used by every landing component.
// It goes to "/dashboard" through the app navigation, so the route guard in App.jsx decides:
// a visitor without a session is sent to /login and returns to /dashboard after the sign in,
// a signed-in user lands on the dashboard at once.
import { followLink } from '../../usePath.js'

const DASHBOARD_PATH = '/dashboard'

/**
 * Link to the dashboard that opens it without a page reload.
 * @param {object} props - Props of the component.
 * @param {string} [props.className] - Class names of the link.
 * @param {(event: import('react').MouseEvent<HTMLAnchorElement>) => void} [props.onClick] - Extra
 *   click handler, called before the navigation (for example to close a menu).
 * @param {import('react').ReactNode} props.children - Link content.
 * @returns {JSX.Element} The link.
 */
export default function DashboardLink({ className, onClick, children }) {
  /**
   * Runs the extra handler, then opens the dashboard.
   * @param {import('react').MouseEvent<HTMLAnchorElement>} event - The click.
   * @returns {void}
   */
  function handleClick(event) {
    onClick?.(event)
    followLink(event)
  }

  return (
    <a href={DASHBOARD_PATH} className={className} onClick={handleClick}>
      {children}
    </a>
  )
}
