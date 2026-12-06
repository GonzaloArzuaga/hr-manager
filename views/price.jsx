import React, { useEffect, useState } from "react";
import Footer from "../components/Footer";
import Navbar from "../components/Navbar";
import Select from "../components/Select";
import { getPublicPlans, requestDemo } from "../lib/api";
import { planModules } from "../lib/plans";

// Todo el contenido de cada plan sale de la tabla plans, que edita el administrador:
// nombre, descripción, precio, límite de empleados, módulos, características y si se
// destaca como "Más popular". Acá solo se decide el ícono de cada tarjeta.
const planIcons = { operativo: "domain", profesional: "verified", a_medida: "corporate" };

const moduleFeatureLabels = {
  fichajes: "Control de fichajes e importación desde Excel",
  sueldos: "Sueldos y recibos digitales",
  estadisticas: "Estadísticas de demanda de personal",
};

function toCard(plan, index) {
  const custom = plan.monthly_price === null || plan.monthly_price === undefined;
  const modules = Array.isArray(plan.modules) ? plan.modules : planModules.map((module) => module.key);
  const extra = Array.isArray(plan.features) ? plan.features : [];
  return {
    code: plan.code,
    name: plan.name,
    icon: planIcons[plan.code] ?? ["domain", "verified", "corporate"][index % 3],
    popular: Boolean(plan.highlighted),
    description: plan.description ?? "",
    price: custom ? "A Medida" : `$${Number(plan.monthly_price).toLocaleString("es-AR", { maximumFractionDigits: 2 })}`,
    priceNote: custom ? "Cotización adaptada a nómina" : undefined,
    features: [
      {
        label: plan.max_employees ? `Hasta ${plan.max_employees} empleados registrados` : "Empleados sin límite, hecho a la medida de tu empresa",
        included: true,
      },
      { label: "Horarios, francos y vacaciones", included: true },
      ...planModules.map((module) => ({ label: moduleFeatureLabels[module.key], included: modules.includes(module.key) })),
      ...extra.map((item) => ({ label: item.label, included: item.included !== false })),
    ],
    action: `Seleccionar Plan ${plan.name}`,
    actionIcon: "arrow",
  };
}

function PlanSkeleton() {
  return (
    <article aria-hidden="true" className="flex flex-col rounded-xl border border-slate-100 bg-white p-6 shadow-sm">
      <div className="skeleton h-4 w-28" />
      <div className="skeleton mt-3 h-3 w-full" />
      <div className="skeleton mt-1.5 h-3 w-3/4" />
      <div className="skeleton mt-5 h-9 w-24" />
      <div className="mt-6 space-y-3">
        {[0, 1, 2, 3, 4].map((item) => <div className="skeleton h-3 w-full" key={item} />)}
      </div>
      <div className="skeleton mt-6 h-11 w-full" />
    </article>
  );
}

function Icon({ name, className = "h-5 w-5" }) {
  const paths = {
    arrow: "M5 12h14m-7-7 7 7-7 7",
    check: "M5 12l4 4L19 6",
    corporate:
      "M3 21h18M5 21V5h9v16m0-10h5v10M8 8h3m-3 4h3m-3 4h3m5 0h2",
    calendar:
      "M8 2v4m8-4v4M3 10h18M5 4h14a2 2 0 012 2v14a2 2 0 01-2 2H5a2 2 0 01-2-2V6a2 2 0 012-2z",
    domain:
      "M3 21h18M5 21V7l8-4v18M19 21V11l-6-4M9 9v.01M9 12v.01M9 15v.01M14 9v.01M14 12v.01M14 15v.01",
    phone:
      "M22 16.92v3a2 2 0 01-2.18 2A19.8 19.8 0 013 5.18 2 2 0 015 3h3a2 2 0 012 1.72c.12.96.36 1.9.7 2.8a2 2 0 01-.45 2.11L9 10.87a16 16 0 006.13 6.13l1.24-1.25a2 2 0 012.11-.45c.9.34 1.84.58 2.8.7A2 2 0 0122 18z",
    verified:
      "M12 3l8 4v5c0 5-3.5 8-8 9-4.5-1-8-4-8-9V7l8-4zm-3 9 2 2 4-4",
  };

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
      <path d={paths[name]} />
    </svg>
  );
}

function PricingCard({ onSelectPlan, plan }) {
  return (
    <article
      className={`relative flex flex-col rounded-xl bg-white p-6 ${
        plan.popular
          ? "z-10 border border-blue-100 shadow-xl shadow-blue-900/10 lg:-translate-y-2"
          : "border border-slate-100 shadow-sm transition-shadow hover:shadow-md"
      }`}
    >
      {plan.popular && (
        <span className="absolute -top-3.5 left-1/2 -translate-x-1/2 whitespace-nowrap rounded-full bg-blue-900 px-3 py-1 text-[11px] font-semibold uppercase tracking-wider text-white shadow-sm">
          Más popular
        </span>
      )}

      <div className={`mb-1 flex items-center justify-between ${plan.popular ? "mt-1" : ""}`}>
        <h2
          className={`text-base font-semibold ${
            plan.popular ? "text-blue-900" : "text-slate-900"
          }`}
        >
          {plan.name}
        </h2>
        <Icon
          className={`h-6 w-6 ${
            plan.popular ? "text-blue-800" : "text-blue-600"
          }`}
          name={plan.icon}
        />
      </div>

      <p className="min-h-8 text-xs leading-relaxed text-slate-600">
        {plan.description}
      </p>

      <div className="my-4 border-b border-slate-100 pb-4">
        <div className="flex items-baseline gap-1">
          <span
            className={`font-extrabold tracking-tight ${
              plan.price === "A Medida"
                ? "text-2xl text-slate-900"
                : `text-4xl ${plan.popular ? "text-blue-900" : "text-slate-900"}`
            }`}
          >
            {plan.price}
          </span>
          {plan.price !== "A Medida" && (
            <span className="text-xs text-slate-500">/ mes</span>
          )}
        </div>
        <p className="mt-1 text-[11px] text-slate-500">
          {plan.priceNote ?? "Facturado mensualmente (USD)"}
        </p>
      </div>

      <div className="flex flex-1 flex-col justify-between">
        <ul className="mb-6 flex flex-col gap-3 py-2">
          {plan.features.map((feature) => (
            <li
              className={`flex items-start gap-2.5 text-xs leading-relaxed ${
                feature.included ? "text-slate-800" : "text-slate-500"
              }`}
              key={feature.label}
            >
              <span
                aria-hidden="true"
                className={`shrink-0 ${
                  feature.included ? "text-blue-800" : "text-slate-400"
                }`}
              >
                {feature.included ? <Icon className="h-4 w-4" name="check" /> : "−"}
              </span>
              <span>{feature.label}</span>
            </li>
          ))}
        </ul>

        <button
          className={`flex min-h-11 items-center justify-center gap-2 rounded-lg px-4 py-3 text-center text-sm font-semibold transition-colors ${
            plan.popular
              ? "bg-blue-900 text-white shadow-md hover:bg-blue-950"
              : "bg-blue-50 text-blue-900 hover:bg-blue-100"
          }`}
          onClick={() => onSelectPlan(plan.code)}
          type="button"
        >
          <span>{plan.action}</span>
          <Icon className="h-4 w-4" name={plan.actionIcon} />
        </button>
      </div>
    </article>
  );
}

// Mismo plazo que request_demo en la base: una solicitud por IP cada 24 h
const DEMO_STORAGE_KEY = "hrmanager-demo-request";
const DEMO_WINDOW_MS = 24 * 60 * 60 * 1000;

function readSentDemo() {
  try {
    const saved = JSON.parse(localStorage.getItem(DEMO_STORAGE_KEY));
    if (saved?.email && Date.now() - saved.sentAt < DEMO_WINDOW_MS) return saved;
    localStorage.removeItem(DEMO_STORAGE_KEY);
  } catch {
    // Almacenamiento bloqueado o dato corrupto: se muestra el formulario
  }
  return null;
}

function DemoForm({ plans, selectedPlan, setSelectedPlan }) {
  const [form, setForm] = useState({ email: "", contactName: "", companyName: "" });
  const [sending, setSending] = useState(false);
  const [error, setError] = useState("");
  const [sent, setSent] = useState(readSentDemo);

  function update(event) {
    setForm((current) => ({ ...current, [event.target.name]: event.target.value }));
    setError("");
  }

  async function submit(event) {
    event.preventDefault();
    setSending(true);
    setError("");
    try {
      const result = await requestDemo({ ...form, planCode: selectedPlan });
      const saved = { email: form.email.trim(), result, sentAt: Date.now() };
      try {
        localStorage.setItem(DEMO_STORAGE_KEY, JSON.stringify(saved));
      } catch {
        // Sin almacenamiento el aviso dura hasta recargar; la base igual limita por IP
      }
      setSent(saved);
      setForm({ email: "", contactName: "", companyName: "" });
    } catch (sendError) {
      setError(sendError.message);
    } finally {
      setSending(false);
    }
  }

  const fieldClass =
    "w-full rounded-lg border border-transparent bg-[#eef3ff] px-4 py-3 text-sm text-slate-900 outline-none transition focus:border-blue-500 focus:ring-2 focus:ring-blue-200";
  const labelClass = "mb-1.5 block text-sm font-medium text-slate-700";

  if (sent) {
    return (
      <div className="space-y-3 py-2 text-center" role="status">
        <span className="mx-auto flex h-11 w-11 items-center justify-center rounded-full bg-emerald-50 text-emerald-600">
          <Icon className="h-6 w-6" name="check" />
        </span>
        <p className="text-base font-bold text-slate-900">
          {sent.result === "updated" ? "Ya teníamos tu solicitud" : "¡Recibimos tu solicitud!"}
        </p>
        <p className="text-sm leading-relaxed text-slate-600">
          {sent.result === "updated" && "Actualizamos los datos. "}
          Un especialista te va a escribir a <strong>{sent.email}</strong> para coordinar la demostración.
        </p>
      </div>
    );
  }

  return (
    <form className="space-y-4" onSubmit={submit}>
      <div>
        <label className={labelClass} htmlFor="demo-email">
          Correo electrónico
        </label>
        <input
          autoComplete="email"
          className={fieldClass}
          id="demo-email"
          maxLength={254}
          name="email"
          onChange={update}
          placeholder="nombre@empresa.com"
          required
          type="email"
          value={form.email}
        />
      </div>
      <div className="grid gap-4 sm:grid-cols-2">
        <div>
          <label className={labelClass} htmlFor="demo-name">
            Nombre y apellido
          </label>
          <input
            autoComplete="name"
            className={fieldClass}
            id="demo-name"
            maxLength={120}
            name="contactName"
            onChange={update}
            placeholder="Opcional"
            value={form.contactName}
          />
        </div>
        <div>
          <label className={labelClass} htmlFor="demo-company">
            Empresa
          </label>
          <input
            autoComplete="organization"
            className={fieldClass}
            id="demo-company"
            maxLength={160}
            name="companyName"
            onChange={update}
            placeholder="Opcional"
            value={form.companyName}
          />
        </div>
      </div>
      <div>
        <label className={labelClass} htmlFor="demo-plan">
          Tipo de Plan interesado
        </label>
        <Select className={fieldClass} id="demo-plan" name="plan" onChange={(event) => setSelectedPlan(event.target.value)} required value={selectedPlan}>
          {plans.map((plan) => (
            <option key={plan.code} value={plan.code}>
              {plan.name}
            </option>
          ))}
        </Select>
      </div>
      {error && (
        <p className="rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700" role="alert">
          {error}
        </p>
      )}
      <button
        className="inline-flex w-full items-center justify-center gap-2 rounded-lg bg-[#082f91] px-4 py-3 text-sm font-bold text-white shadow-md transition-colors hover:bg-blue-900 focus:outline-none focus:ring-2 focus:ring-blue-400 focus:ring-offset-2 disabled:opacity-60"
        disabled={sending}
        type="submit"
      >
        {sending ? "Enviando..." : "Coordinar con un Especialista"}
        <Icon className="h-4 w-4" name="calendar" />
      </button>
    </form>
  );
}

export default function Price() {
  const [plans, setPlans] = useState(null);
  const [plansError, setPlansError] = useState("");
  const [selectedPlan, setSelectedPlan] = useState("profesional");

  // Los planes se piden apenas abre la aplicación (main.jsx), así que normalmente ya están
  function loadPlans() {
    setPlansError("");
    getPublicPlans()
      .then((rows) => setPlans(rows.map(toCard)))
      .catch((error) => setPlansError(error.message));
  }
  useEffect(loadPlans, []);

  function selectPlan(planCode) {
    setSelectedPlan(planCode);
    document.getElementById("contacto")?.scrollIntoView({
      behavior: "smooth",
      block: "start",
    });
  }

  return (
    <div className="flex min-h-screen flex-col bg-[#f8f9ff] font-sans text-slate-900 antialiased">
      <Navbar
        brandHref="/home"
        links={[
          { href: "/home", label: "Inicio" },
          { href: "/about", label: "Sobre Nosotros" },
          { current: true, href: "/price", label: "Precios" },
        ]}
      />

      <main className="w-full flex-1 bg-[#f8f9ff]">
        <section className="mx-auto w-full max-w-7xl px-5 py-10 sm:px-8 sm:py-12 lg:px-12">
          <div className="mx-auto flex max-w-3xl flex-col items-center text-center">
            <h1 className="mb-2 text-3xl font-bold leading-tight tracking-tight text-slate-900 sm:text-4xl">
              Inversión transparente adaptada a la escala de su organización
            </h1>
            <p className="max-w-2xl text-base leading-relaxed text-slate-600">
              Sin costos ocultos. Automatice turnos, francos y liquidaciones
              con respaldo legal completo y soporte dedicado.
            </p>
          </div>

          <div aria-busy={!plans} className="mt-8 grid grid-cols-1 items-stretch gap-6 lg:grid-cols-3">
            {plans
              ? plans.map((plan) => (
                  <PricingCard
                    key={plan.code}
                    onSelectPlan={selectPlan}
                    plan={plan}
                  />
                ))
              : !plansError && [0, 1, 2].map((item) => <PlanSkeleton key={item} />)}
          </div>
          {plansError && (
            <div className="mt-6 rounded-xl border border-rose-100 bg-rose-50 px-4 py-3 text-center text-sm text-rose-700" role="alert">
              No pudimos cargar los planes.{" "}
              <button className="font-semibold underline" onClick={loadPlans} type="button">Reintentar</button>
            </div>
          )}

          <div className="mt-6 flex flex-wrap items-center justify-around gap-4 rounded-xl bg-[#eff4ff] px-4 py-4 text-sm text-slate-600">
            <div className="flex items-center gap-2">
              <Icon className="h-5 w-5 text-blue-800" name="domain" />
              <span>Cancelación flexible sin permanencia forzosa</span>
            </div>
          </div>
        </section>

        <section
          aria-labelledby="demo-title"
          className="mx-auto mb-12 w-full max-w-7xl scroll-mt-16 px-5 sm:px-8 lg:px-12"
          id="contacto"
        >
          <div className="grid gap-8 rounded-2xl bg-[#082f91] p-6 text-white shadow-xl shadow-blue-950/15 sm:p-8 lg:grid-cols-12 lg:items-start lg:gap-10 lg:p-10">
            <div className="lg:col-span-7">
              <p className="mb-3 text-xs font-bold uppercase tracking-wider text-blue-200">
                Implementación y asesoría directa
              </p>
              <h2
                className="mb-4 max-w-4xl text-2xl font-extrabold leading-tight text-white sm:text-3xl lg:text-4xl"
                id="demo-title"
              >
                Modernice la gestión de personas en su organización hoy mismo
              </h2>
              <p className="max-w-3xl text-sm leading-relaxed text-blue-100 sm:text-base">
                Conozca cómo digitalizar francos, horarios y nóminas con una
                demostración guiada adaptada a la dotación de su organización.
              </p>
            </div>

            <div className="rounded-xl bg-white p-5 text-slate-900 shadow-lg sm:p-6 lg:col-span-5 lg:p-7">
              <h3 className="mb-4 text-lg font-bold text-slate-900">
                Agendar Demo Guiada
              </h3>
              <DemoForm plans={plans ?? []} selectedPlan={selectedPlan} setSelectedPlan={setSelectedPlan} />
              <p className="mt-4 text-center text-xs text-slate-500">
                Usaremos tus datos únicamente para coordinar la demostración.
              </p>
            </div>
          </div>
        </section>
      </main>

      <Footer />
    </div>
  );
}
