import React from "react";

function Icon({ path, className }) {
  return (
    <svg
      aria-hidden="true"
      className={className}
      fill="none"
      stroke="currentColor"
      strokeLinecap="round"
      strokeLinejoin="round"
      strokeWidth="1.8"
      viewBox="0 0 24 24"
    >
      <path d={path} />
    </svg>
  );
}

// Botón de información que despliega un panel al pasar el mouse o al tomar foco.
// items: [{ heading?, content }]
export default function InfoTooltip({ id, label, title, items }) {
  return (
    <div className="group relative shrink-0">
      <button
        aria-describedby={id}
        aria-label={label}
        className="inline-flex h-8 w-8 items-center justify-center rounded-lg border border-blue-100 bg-blue-50 text-blue-700 transition hover:bg-blue-100 focus:outline-none focus:ring-2 focus:ring-blue-400"
        type="button"
      >
        <Icon
          className="h-4 w-4"
          path="M12 8h.01M11 12h1v4h1m-1 5a9 9 0 1 0 0-18 9 9 0 0 0 0 18Z"
        />
      </button>
      <section
        aria-label={label}
        className="pointer-events-none invisible absolute right-0 top-full z-30 mt-2 w-[min(22rem,calc(100vw-2rem))] translate-y-1 rounded-xl border border-slate-200 bg-white p-4 text-left font-normal tracking-normal opacity-0 shadow-xl transition duration-150 group-hover:pointer-events-auto group-hover:visible group-hover:translate-y-0 group-hover:opacity-100 group-focus-within:pointer-events-auto group-focus-within:visible group-focus-within:translate-y-0 group-focus-within:opacity-100"
        id={id}
        role="tooltip"
      >
        <h3 className="mb-3 text-xs font-bold text-blue-700">{title}</h3>
        <ul className="space-y-3 text-[0.625rem] leading-relaxed text-slate-600">
          {items.map((item, index) => (
            <li className="flex items-start gap-2" key={index}>
              <Icon
                className="mt-0.5 h-3 w-3 shrink-0 text-blue-600"
                path="M5 13l4 4L19 7"
              />
              <span>
                {item.heading && (
                  <>
                    <strong className="text-slate-800">{item.heading}</strong>{" "}
                  </>
                )}
                {item.content}
              </span>
            </li>
          ))}
        </ul>
      </section>
    </div>
  );
}
