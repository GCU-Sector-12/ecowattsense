// Coloured state dot, used by StateBadge.
import { Box } from '@mantine/core'
import { stateColors } from '../data/ui.js'

/**
 * Small filled circle in the status colour. StateBadge puts the word next to it.
 * @param {object} props - State name and diameter in pixels.
 * @returns {JSX.Element} Decorative dot, hidden from screen readers.
 */
export default function StatusDot({ state, size = 12 }) {
  return (
    <Box
      component="span"
      w={size}
      h={size}
      bg={stateColors[state]}
      style={{ borderRadius: '50%', display: 'inline-block', flexShrink: 0 }}
      aria-hidden="true"
    />
  )
}
