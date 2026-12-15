/** A decorative ribbon shared by the sign-in canvas and traffic summary. */
export function FlowLines() {
  return (
    <svg
      aria-hidden
      className="flow-lines"
      fill="none"
      preserveAspectRatio="none"
      viewBox="0 0 600 200"
    >
      {Array.from({ length: 34 }, (_, i) => (
        <path
          key={i}
          d={`M-5 ${142 + i * 1.65} C154 ${140 - i * 3.3} 200 ${16 + i * 5.6} 315 ${95 + i * 2.1} S482 ${210 - i * 5.2} 610 ${17 + i * 2.8}`}
          stroke="currentColor"
          strokeWidth="1"
          vectorEffect="non-scaling-stroke"
        />
      ))}
    </svg>
  );
}
