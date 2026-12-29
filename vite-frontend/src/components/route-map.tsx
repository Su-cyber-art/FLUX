const LINES = [
  "M140 -40V380L300 540V860",
  "M-40 620H260L420 460H760L880 340V-40",
  "M1240 120H1100L1020 200V420L1140 540V860",
  "M-40 690H700L860 530H1240",
  "M600 -40V240L460 380V560L600 700V860",
  "M-40 100H700L900 300H1240",
];
const STOPS = [
  [60, 100],
  [330, 100],
  [500, 100],
  [1130, 300],
  [600, 30],
  [600, 770],
  [140, 260],
  [300, 770],
  [80, 620],
  [880, 120],
  [120, 690],
  [440, 690],
  [960, 530],
  [1170, 120],
  [1140, 700],
];
/** Interchanges sit where two lines cross. */
const CROSSINGS = [
  [140, 100],
  [600, 100],
  [880, 280],
  [1020, 300],
  [300, 580],
  [300, 690],
  [590, 690],
  [1130, 530],
];

/** Decorative transit map behind the sign-in card. */
export function RouteMap() {
  return (
    <svg
      aria-hidden
      className="route-map"
      fill="none"
      preserveAspectRatio="xMidYMid slice"
      stroke="var(--native-hairline)"
      viewBox="0 0 1200 800"
    >
      {LINES.map((d) => (
        <path key={d} d={d} strokeLinejoin="round" strokeWidth={13} />
      ))}
      {STOPS.map(([x, y]) => (
        <circle
          key={`${x}-${y}`}
          cx={x}
          cy={y}
          fill="var(--native-canvas)"
          r={9}
          strokeWidth={5}
        />
      ))}
      {CROSSINGS.map(([x, y]) => (
        <circle
          key={`${x}-${y}`}
          cx={x}
          cy={y}
          fill="var(--native-canvas)"
          r={14}
          stroke="var(--native-ink-3)"
          strokeWidth={5}
        />
      ))}
    </svg>
  );
}
