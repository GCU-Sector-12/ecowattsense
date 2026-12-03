// Reusable device-state badge: a dot and a word. The computer table, history reports,
// status donut legend and stat cards use it. Render <StateBadge state={state_name} />.
import { Badge } from '@mantine/core'
import StatusDot from './components/StatusDot.jsx'

import { stateColors, stateLabels } from './data/ui.js'

// The state is always shown with a word, never with colour only (ui-style-guide.md).
// Mantine Badge in the "light" variant: tinted background, status colour text, dot on the left.
// Dot diameter in pixels for each badge size.
const DOT_SIZES = { xs: 6, sm: 6, md: 8, lg: 8, xl: 10 }
/**
 * Accessible state badge with a word and status dot.
 * @param {object} props - Badge options.
 * @param {string} props.state - API state_name; any other value shows a grey "Unknown".
 * @param {'xs'|'sm'|'md'|'lg'|'xl'} [props.size] - Badge size.
 * @returns {JSX.Element} Rendered content.
 */
export default function StateBadge({ state, size = 'lg' }) {
  const known = Object.hasOwn(stateLabels, state)
  // Unknown states borrow the grey of no_data.
  const colorState = known ? state : 'no_data'
  return (
    <Badge
      variant="light"
      color={stateColors[colorState]}
      // Amber text is hard to read, so the Idle word uses the text colour.
      c={state === 'idle' ? 'var(--ews-text)' : undefined}
      radius="md"
      size={size}
      tt="none"
      fw={500}
      leftSection={<StatusDot state={colorState} size={DOT_SIZES[size]} />}
    >
      {known ? stateLabels[state] : 'Unknown'}
    </Badge>
  )
}
