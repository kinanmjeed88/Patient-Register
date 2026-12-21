export function AppMark(): JSX.Element {
  return (
    <svg viewBox="0 0 1024 1024" role="img" aria-label="Echo Report Studio">
      <defs>
        <linearGradient id="app-mark-gradient" x1="0.05" y1="0" x2="0.95" y2="1">
          <stop offset="0" stopColor="#5eead4" />
          <stop offset="0.4" stopColor="#22d3ee" />
          <stop offset="0.75" stopColor="#0891b2" />
          <stop offset="1" stopColor="#0e7490" />
        </linearGradient>
      </defs>
      <rect width="1024" height="1024" rx="232" fill="url(#app-mark-gradient)" />
      <path
        d="M512 800c-12 0-22-4-32-12-72-56-150-114-198-184-39-58-36-136 9-182 44-46 119-48 165-5 19 17 37 37 56 63 19-26 37-46 56-63 46-43 121-41 165 5 45 46 48 124 9 182-48 70-126 128-198 184-10 8-20 12-32 12z"
        fill="#ffffff"
      />
      <path
        d="M268 552h84l28-76 40 162 38-124 28 76h100"
        fill="none"
        stroke="#0e7490"
        strokeWidth="34"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}
