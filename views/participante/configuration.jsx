import React, { useEffect, useRef, useState } from "react";
import { DateField, TimeField } from "../../components/DateTimeFields";
import { fieldClass, labelClass } from "../../components/fieldStyles";
import { confirmDialog, promptDialog, toast } from "../../lib/feedback";
import { store } from "../../lib/store";
import CompanyCatalogs from "../../components/CompanyCatalogs";
import CompanyHolidays from "../../components/CompanyHolidays";
import InfoTooltip from "../../components/InfoTooltip";
import PasswordForm from "../../components/PasswordForm";
import { CheckIcon, PlusIcon } from "../../components/icons";
import StepperInput, { stepperValidityMessage } from "../../components/StepperInput";
import {
  adminUpdatePlan,
  adminUpdateProfile,
  listPlans,
  removeProfilePhoto,
  updatePassword,
  updatePassword as changePassword,
  uploadProfilePhoto,
} from "../../lib/api";
import { allModuleKeys, planModules } from "../../lib/plans";
import {
  MIN_DAYS_OFF_NOTICE,
  MIN_WEEKLY_DAYS_OFF,
  VACATION_BASE_NOTICE,
  VACATION_EMPLOYER_NOTICE,
  VACATION_MIN_BLOCK,
  LAST_LEGAL_RANGE_FROM,
  getBusinessRules,
  isLegalRange,
  legalMinDays,
  rangeLabel,
  saveBusinessRules,
  vacationNoticeOf,
} from "../../data/businessRules";
import {
  getShiftTypes,
  saveShiftTypes,
} from "../../data/shiftTypes";

const inputClassName =
  "w-full rounded-lg border-0 bg-[#f1f5fa] px-3 py-2 text-[0.5625rem] text-slate-900 focus:ring-2 focus:ring-blue-600";
const smallInputClassName =
  "w-full sm:w-20 rounded-md border-0 bg-[#edf2f8] px-2 py-2.5 text-center text-[0.5625rem] font-semibold text-slate-800 focus:ring-1 focus:ring-blue-500";

function Icon({ path, className = "h-4 w-4" }) {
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

function SectionTitle({ icon, children }) {
  return (
    <div className="mb-3 flex items-center gap-2">
      {icon && <Icon className="h-4 w-4 text-blue-800" path={icon} />}
      <h2 className="text-sm font-bold tracking-tight text-slate-900">
        {children}
      </h2>
    </div>
  );
}

function FormField({ label, className = inputClassName, ...inputProps }) {
  return (
    <label className="block text-[0.6875rem] font-semibold text-slate-700">
      {label}
      {inputProps.type === "time" ? (
        <span className="mt-2 block">
          <TimeField className={className} {...inputProps} type={undefined} />
        </span>
      ) : (
        <input className={`${className} mt-2 block`} {...inputProps} />
      )}
    </label>
  );
}

function PasswordRequirement({ valid, children }) {
  return (
    <span
      className={`inline-flex items-center gap-1 rounded-full px-2.5 py-1 text-[0.625rem] font-semibold ${
        valid
          ? "bg-blue-50 text-blue-800"
          : "bg-slate-100 text-slate-500"
      }`}
    >
      <Icon
        className="h-3 w-3"
        path={
          valid
            ? "M5 13l4 4L19 7"
            : "M6 18L18 6M6 6l12 12"
        }
      />
      {children}
    </span>
  );
}

const planInputClassName =
  "mt-1 w-full rounded-lg border border-slate-200 bg-slate-50/70 px-2.5 py-1.5 text-[0.5625rem] font-normal focus:border-blue-500 focus:bg-white focus:outline-none focus:ring-1 focus:ring-blue-500";
const planLabelClassName = "block text-[0.6875rem] font-semibold text-slate-700";

// Misma regla que el disparador plans_order (actualizacion_v10_orden_precios.sql),
// para el precio y para el máximo de empleados: en el orden de sort_order cada plan
// supera al anterior y solo el último puede quedar vacío (a convenir / sin límite).
// Los valores se cargan de a 1, así que el rango aceptado va del plan anterior + 1
// al plan siguiente - 1.
const planRangeMessages = {
  monthly_price: {
    min: (value) => `El precio mínimo aceptado es de ${value}`,
    max: (value) => `El precio máximo aceptado es de ${value}`,
    empty: (value) => `Este plan no puede quedar a convenir. El precio mínimo aceptado es de ${value}`,
    step: "El precio tiene que ser un número entero",
  },
  max_employees: {
    min: (value) => `La cantidad mínima de empleados aceptada es de ${value}`,
    max: (value) => `La cantidad máxima de empleados aceptada es de ${value}`,
    empty: (value) => `Este plan no puede quedar sin límite. La cantidad mínima de empleados aceptada es de ${value}`,
    step: "La cantidad de empleados tiene que ser un número entero",
  },
};

function planRangeError(plans, code, field, rawValue) {
  const messages = planRangeMessages[field];
  const value = rawValue === "" || rawValue === null ? null : Number(rawValue);
  const index = plans.findIndex((item) => item.code === code);
  const values = (list) => list.map((item) => item[field]).filter((item) => item !== null && item !== "").map(Number);
  const previous = values(plans.slice(0, index));
  const next = values(plans.slice(index + 1));
  const minimum = previous.length ? Math.floor(Math.max(...previous)) + 1 : 1;
  const maximum = next.length ? Math.ceil(Math.min(...next)) - 1 : Infinity;

  if (value === null) return index < plans.length - 1 ? messages.empty(minimum) : "";
  if (value < minimum) return messages.min(minimum);
  if (value > maximum) return messages.max(maximum);
  return "";
}

function PlanEditor({ plan, plans, onSaved }) {
  const [form, setForm] = useState({
    ...plan,
    monthly_price: plan.monthly_price ?? "",
    max_employees: plan.max_employees ?? "",
    description: plan.description ?? "",
    modules: Array.isArray(plan.modules) ? plan.modules : allModuleKeys,
    features: Array.isArray(plan.features) ? plan.features.map((item) => ({ ...item })) : [],
    highlighted: Boolean(plan.highlighted),
  });
  const [saving, setSaving] = useState(false);
  const [fieldErrors, setFieldErrors] = useState({ monthly_price: "", max_employees: "" });

  function clearFieldError(name) {
    if (name in fieldErrors) setFieldErrors((current) => ({ ...current, [name]: "" }));
  }

  // Reemplaza el globo del navegador (mínimo 1, enteros) por el mensaje en rojo del campo
  function handleInvalid(event) {
    event.preventDefault();
    const { name, validity } = event.target;
    const message = validity.rangeUnderflow ? planRangeMessages[name].min(1) : planRangeMessages[name].step;
    setFieldErrors((current) => ({ ...current, [name]: message }));
    toast.error(message);
  }

  // Características que muestra la página de Precios (además del límite y los módulos)
  function updateFeature(index, changes) {
    setForm((current) => ({
      ...current,
      features: current.features.map((item, position) => (position === index ? { ...item, ...changes } : item)),
    }));
  }

  function update(event) {
    clearFieldError(event.target.name);
    setForm((current) => ({ ...current, [event.target.name]: event.target.value }));
  }

  function stepField(name, next) {
    clearFieldError(name);
    setForm((current) => ({ ...current, [name]: String(next) }));
  }

  function toggleModule(key) {
    setForm((current) => ({
      ...current,
      modules: current.modules.includes(key)
        ? current.modules.filter((item) => item !== key)
        : allModuleKeys.filter((item) => item === key || current.modules.includes(item)),
    }));
  }

  async function submit(event) {
    event.preventDefault();
    const errors = {
      monthly_price: planRangeError(plans, plan.code, "monthly_price", form.monthly_price),
      max_employees: planRangeError(plans, plan.code, "max_employees", form.max_employees),
    };
    setFieldErrors(errors);
    const problem = errors.monthly_price || errors.max_employees;
    if (problem) {
      toast.error(problem);
      return;
    }
    setSaving(true);
    try {
      await adminUpdatePlan(form);
      toast.success(`Se guardó el plan ${form.name}.`);
      onSaved();
    } catch (error) {
      // Errores del disparador plans_order: se marcan en el campo que corresponde
      if (/empleados/.test(error.message)) setFieldErrors((current) => ({ ...current, max_employees: error.message }));
      else if (/precio|a convenir/.test(error.message)) setFieldErrors((current) => ({ ...current, monthly_price: error.message }));
      toast.error(error.message);
    } finally {
      setSaving(false);
    }
  }

  return (
    <form className="rounded-lg border border-slate-200/80 p-3" onSubmit={submit}>
      <p className="mb-2 text-[0.5625rem] font-bold uppercase tracking-wider text-slate-400">
        Código: {plan.code}
      </p>
      <div className="grid grid-cols-1 gap-2.5 sm:grid-cols-2">
        <label className={planLabelClassName}>
          Nombre
          <input className={planInputClassName} name="name" onChange={update} required value={form.name} />
        </label>
        <label className={planLabelClassName}>
          Precio mensual (USD)
          <StepperInput
            className={planInputClassName.replace("mt-1 ", "")}
            error={fieldErrors.monthly_price}
            id={`plan-${plan.code}-price`}
            label="precio"
            name="monthly_price"
            onInvalid={handleInvalid}
            onChange={update}
            onStep={stepField}
            placeholder="Vacío: a convenir"
            value={form.monthly_price}
          />
        </label>
        <label className={planLabelClassName}>
          Máximo de empleados activos
          <StepperInput
            className={planInputClassName.replace("mt-1 ", "")}
            error={fieldErrors.max_employees}
            id={`plan-${plan.code}-max-employees`}
            label="máximo de empleados"
            name="max_employees"
            onInvalid={handleInvalid}
            onChange={update}
            onStep={stepField}
            placeholder="Vacío: sin límite"
            value={form.max_employees}
          />
        </label>
        <label className={planLabelClassName}>
          Descripción
          <input className={planInputClassName} name="description" onChange={update} value={form.description} />
        </label>
      </div>
      <fieldset className="mt-3">
        <legend className={planLabelClassName}>Módulos incluidos</legend>
        <p className="mt-0.5 text-[0.5625rem] text-slate-500">
          Horarios, francos, vacaciones y empleados están en todos los planes.
        </p>
        <div className="mt-1.5 grid grid-cols-1 gap-1.5">
          {planModules.map((module) => {
            const checked = form.modules.includes(module.key);
            return (
              <label
                className={`flex cursor-pointer items-start gap-2 rounded-lg border px-2.5 py-2 text-[0.625rem] transition-colors ${
                  checked
                    ? "border-blue-200 bg-blue-50/70 text-blue-900"
                    : "border-slate-200 text-slate-600 hover:bg-slate-50"
                }`}
                key={module.key}
              >
                <input
                  checked={checked}
                  className="mt-0.5 h-3.5 w-3.5 shrink-0 rounded border-slate-300 text-blue-700 focus:ring-blue-500"
                  name={`module-${module.key}`}
                  onChange={() => toggleModule(module.key)}
                  type="checkbox"
                />
                <span>
                  <span className="block font-semibold">{module.label}</span>
                  <span className="block text-[0.5625rem] text-slate-500">{module.detail}</span>
                </span>
              </label>
            );
          })}
        </div>
      </fieldset>
      <fieldset className="mt-3">
        <legend className={planLabelClassName}>Características en la página de Precios</legend>
        <p className="mt-0.5 text-[0.5625rem] text-slate-500">
          El límite de empleados y los módulos se muestran solos. Acá van el soporte y cualquier otro beneficio.
          Destildá "Incluida" para mostrarla tachada como no incluida.
        </p>
        <div className="mt-1.5 space-y-1.5">
          {form.features.map((feature, index) => (
            <div className="flex items-center gap-2" key={index}>
              <input
                aria-label={`Característica ${index + 1}`}
                className={planInputClassName.replace("mt-1 ", "")}
                maxLength={120}
                onChange={(event) => updateFeature(index, { label: event.target.value })}
                placeholder="Ej. Soporte técnico 24/7"
                value={feature.label}
              />
              <label className="flex shrink-0 items-center gap-1 text-[0.5625rem] text-slate-600">
                <input
                  checked={feature.included !== false}
                  className="h-3.5 w-3.5 rounded border-slate-300 text-blue-700 focus:ring-blue-500"
                  onChange={(event) => updateFeature(index, { included: event.target.checked })}
                  type="checkbox"
                />
                Incluida
              </label>
              <button
                aria-label={`Quitar la característica ${index + 1}`}
                className="shrink-0 rounded-md px-1.5 py-1 text-[0.625rem] font-bold text-rose-600 hover:bg-rose-50"
                onClick={() => setForm((current) => ({ ...current, features: current.features.filter((_, position) => position !== index) }))}
                type="button"
              >
                ×
              </button>
            </div>
          ))}
          {form.features.length < 12 && (
            <button
              className="inline-flex items-center gap-1 rounded-md border border-dashed border-slate-300 px-2 py-1 text-[0.5625rem] font-semibold text-slate-600 hover:bg-slate-50"
              onClick={() => setForm((current) => ({ ...current, features: [...current.features, { label: "", included: true }] }))}
              type="button"
            >
              <PlusIcon className="h-2.5 w-2.5" />
              Agregar característica
            </button>
          )}
        </div>
      </fieldset>
      <label className="mt-3 flex items-center gap-2 text-[0.625rem] text-slate-700">
        <input
          checked={form.highlighted}
          className="h-3.5 w-3.5 rounded border-slate-300 text-blue-700 focus:ring-blue-500"
          onChange={(event) => setForm((current) => ({ ...current, highlighted: event.target.checked }))}
          type="checkbox"
        />
        Destacar como "Más popular" en la página de Precios
      </label>
      <div className="mt-3 flex justify-end">
        <button
          className="inline-flex items-center gap-1.5 rounded-lg bg-[#1e40af] px-3.5 py-1.5 text-[0.5625rem] font-semibold text-white shadow-sm hover:bg-blue-800 disabled:opacity-60"
          disabled={saving}
          type="submit"
        >
          <CheckIcon />
          {saving ? "Guardando..." : "Guardar plan"}
        </button>
      </div>
    </form>
  );
}

function AdminConfiguration() {
  const [plans, setPlans] = useState([]);
  const [name, setName] = useState(store.user?.name ?? "");
  const [savingName, setSavingName] = useState(false);

  function loadPlans() {
    listPlans()
      .then(setPlans)
      .catch((error) => toast.error(error.message));
  }

  useEffect(loadPlans, []);

  async function saveName(event) {
    event.preventDefault();
    setSavingName(true);
    try {
      await adminUpdateProfile(name.trim());
      toast.success("Se guardó tu nombre.");
    } catch (error) {
      toast.error(error.message);
    } finally {
      setSavingName(false);
    }
  }

  return (
    <div className="flex min-h-screen bg-[#f5f7ff] font-sans text-slate-800 antialiased">
      <main className="min-w-0 flex-1 px-4 py-4 md:px-5">
        <div className="mx-auto max-w-[93.75rem] space-y-4">
          <header>
            <nav
              aria-label="Ruta de navegación"
              className="mb-1 flex items-center gap-2 text-[0.5625rem] font-semibold uppercase tracking-wider text-slate-500"
            >
              <span>Administración del sistema</span>
              <span aria-hidden="true">›</span>
              <span className="text-blue-700">Configuración</span>
            </nav>
            <h1 className="page-title">Configuración</h1>
          </header>

          <section className="rounded-xl border border-slate-200/90 bg-white p-4 shadow-sm">
            <div className="mb-3 border-b border-slate-100 pb-2.5">
              <h2 className="text-sm font-bold tracking-tight text-slate-900">Planes</h2>
              <p className="mt-0.5 text-[0.625rem] text-slate-500">
                El máximo de empleados se controla al dar de alta o reactivar empleados. Los cambios valen desde ese momento para
                todas las empresas del plan.
              </p>
            </div>
            <div className="grid grid-cols-1 gap-3 xl:grid-cols-3">
              {plans.map((plan) => (
                <PlanEditor key={`${plan.code}-${plan.updated_at}`} onSaved={loadPlans} plan={plan} plans={plans} />
              ))}
            </div>
          </section>

          <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
            <section className="rounded-xl border border-slate-200/90 bg-white p-4 shadow-sm">
              <div className="mb-3 border-b border-slate-100 pb-2.5">
                <h2 className="text-sm font-bold tracking-tight text-slate-900">Mi cuenta</h2>
                <p className="mt-0.5 text-[0.625rem] text-slate-500">{store.user?.email}</p>
              </div>
              <form className="space-y-3" onSubmit={saveName}>
                <label className={planLabelClassName}>
                  Nombre visible
                  <input
                    className={planInputClassName}
                    onChange={(event) => setName(event.target.value)}
                    required
                    value={name}
                  />
                </label>
                <div className="flex justify-end">
                  <button
                    className="rounded-lg bg-[#1e40af] px-3.5 py-1.5 text-[0.5625rem] font-semibold text-white shadow-sm hover:bg-blue-800 disabled:opacity-60"
                    disabled={savingName}
                    type="submit"
                  >
                    {savingName ? "Guardando..." : "Guardar nombre"}
                  </button>
                </div>
              </form>
            </section>
            <section className="rounded-xl border border-slate-200/90 bg-white p-4 shadow-sm">
              <div className="mb-3 border-b border-slate-100 pb-2.5">
                <h2 className="text-sm font-bold tracking-tight text-slate-900">Cambiar contraseña</h2>
              </div>
              <PasswordForm
                onSubmit={async (password) => {
                  await updatePassword(password);
                  toast.success("Tu contraseña se actualizó.");
                }}
                submitLabel="Cambiar contraseña"
              />
            </section>
          </div>
        </div>
      </main>
    </div>
  );
}

function ParticipantConfiguration({ userType = "company" }) {
  // Solo la cuenta Empresa configura el negocio. El Encargado y el Empleado
  // únicamente administran los datos de su propio usuario.
  const isCompany = userType === "company";
  // La cuenta Empresa tiene nombre visible y avatar fijos: no sube foto.
  const usesProfilePhoto = !isCompany;
  const user = {
    name: store.user?.name ?? "",
    role: store.user?.role ?? "",
    email: store.account?.email ?? "",
    avatarUrl: store.user?.avatarUrl,
  };

  const [rules, setRules] = useState(getBusinessRules);
  const [vacationRanges, setVacationRanges] = useState(
    () => getBusinessRules().vacationRanges,
  );
  const [newRange, setNewRange] = useState({ from: "", days: "" });
  // Errores por campo para marcarlos en rojo: reglas (por nombre), días de cada
  // tramo (por id) y el tramo nuevo (from / days)
  const [ruleErrors, setRuleErrors] = useState({});
  const [rangeDayErrors, setRangeDayErrors] = useState({});
  const [newRangeErrors, setNewRangeErrors] = useState({});
  const [shiftTypes, setShiftTypes] = useState(getShiftTypes);
  const [newShiftType, setNewShiftType] = useState({
    name: "",
    start: "",
    end: "",
  });
  const [email, setEmail] = useState(user.email);
  const [savedEmail, setSavedEmail] = useState(user.email);
  const [profilePhotoUrl, setProfilePhotoUrl] = useState(user.avatarUrl);
  const [uploadingPhoto, setUploadingPhoto] = useState(false);
  const [currentPassword, setCurrentPassword] = useState("");
  const [newPassword, setNewPassword] = useState("");
  const [confirmPassword, setConfirmPassword] = useState("");
  const [notice, setNotice] = useState("");
  const [saving, setSaving] = useState(false);
  const [savingRules, setSavingRules] = useState(false);
  const profilePhotoInput = useRef(null);


  // Política de contraseñas del RNF-03
  const passwordRequirements = {
    length: newPassword.length >= 8,
    symbol: /[^A-Za-z0-9]/.test(newPassword),
  };
  const passwordIsValid = Object.values(passwordRequirements).every(Boolean);

  function updateRule(event) {
    const { name, value, type } = event.target;
    // La fecha desde la que se acumulan los francos adeudados es texto; el
    // resto de las reglas son números (vacío queda vacío hasta completarlo).
    const parsed = type === "date" ? value || null : value === "" ? "" : Number(value);
    setRules((current) => ({ ...current, [name]: parsed }));
    setRuleErrors((current) => ({ ...current, [name]: "" }));
    setNotice("");
  }

  function stepRule(name, next) {
    setRules((current) => ({ ...current, [name]: next }));
    setRuleErrors((current) => ({ ...current, [name]: "" }));
    setNotice("");
  }

  // Reemplaza el globo del navegador por el mensaje en rojo del campo
  function invalidRule(event) {
    event.preventDefault();
    const { name } = event.target;
    setRuleErrors((current) => ({ ...current, [name]: stepperValidityMessage(event.target) }));
  }

  // Guarda en la base y vuelve a leer lo guardado
  async function persistRules(nextRules, successMessage) {
    setSaving(true);
    setNotice("");
    try {
      await saveBusinessRules(nextRules);
      setRules(getBusinessRules());
      setVacationRanges(getBusinessRules().vacationRanges);
      toast.success(successMessage);
      return true;
    } catch (error) {
      setNotice(error.message);
      return false;
    } finally {
      setSaving(false);
    }
  }

  async function saveRules(event) {
    event.preventDefault();
    const badRanges = Object.fromEntries(
      vacationRanges
        .map((range, index) => {
          const min = rangeMinDays(index);
          const max = rangeMaxDays(index);
          if (!Number.isInteger(range.days) || range.days < min) return [range.id, `El mínimo aceptado es de ${min}.`];
          if (max !== undefined && range.days > max) return [range.id, `El máximo aceptado es de ${max}.`];
          return null;
        })
        .filter(Boolean),
    );
    setRangeDayErrors(badRanges);
    if (Object.keys(badRanges).length) {
      toast.error("Cada tramo debe tener al menos los días del artículo 150, más días que el tramo anterior y menos que el siguiente.");
      return;
    }
    setSavingRules(true);
    await persistRules({ ...rules, vacationRanges }, "Reglas guardadas. Se aplican a las solicitudes nuevas.");
    setSavingRules(false);
  }

  async function persistShiftTypes(updatedTypes, successMessage) {
    setSaving(true);
    setNotice("");
    try {
      await saveShiftTypes(updatedTypes);
      setShiftTypes(getShiftTypes());
      toast.success(successMessage);
      return true;
    } catch (error) {
      setNotice(error.message);
      return false;
    } finally {
      setSaving(false);
    }
  }

  function updateShiftType(shiftId, field, value) {
    setShiftTypes((current) =>
      current.map((shift) =>
        shift.id === shiftId ? { ...shift, [field]: value } : shift,
      ),
    );
    setNotice("");
  }

  async function addShiftType(event) {
    event.preventDefault();
    const shift = {
      id: `nuevo-${Date.now()}`,
      name: newShiftType.name.trim(),
      start: newShiftType.start,
      end: newShiftType.end,
    };
    if (!shift.name || !shift.start || !shift.end || shift.start === shift.end) {
      setNotice("Completá el nombre y un horario de inicio distinto del de fin.");
      return;
    }
    const updatedTypes = [...shiftTypes, shift];
    if (await persistShiftTypes(updatedTypes, "Tipo de turno agregado y guardado.")) {
      setNewShiftType({ name: "", start: "", end: "" });
    }
  }

  async function saveConfiguredShiftTypes(event) {
    event.preventDefault();
    await persistShiftTypes(shiftTypes, "Tipos de turnos guardados.");
  }

  async function removeShiftType(shiftId) {
    const updatedTypes = shiftTypes.filter((shift) => shift.id !== shiftId);
    await persistShiftTypes(
      updatedTypes,
      "Tipo de turno quitado. Los horarios ya asignados con ese turno se conservan.",
    );
  }

  // Los tramos propios van después de los 20 años: el nuevo cierra el último
  // tramo (que queda sin límite) y pasa a ser el último, sin dejar huecos.
  const openRange = vacationRanges.find((range) => range.monthsTo === null);
  const newRangeMinFrom = (openRange?.monthsFrom ?? LAST_LEGAL_RANGE_FROM) + 1;
  // Se carga en años; la base guarda meses (años × 12).
  const newRangeMinYears = Math.ceil(newRangeMinFrom / 12);
  // Los días crecen con la antigüedad: cada tramo, más que el anterior.
  // Para darle más días a un tramo que al siguiente, primero hay que subir el siguiente.
  const rangeMaxDays = (index) => {
    const nextDays = Number(vacationRanges[index + 1]?.days);
    return nextDays ? nextDays - 1 : undefined;
  };
  const rangeMinDays = (index) =>
    Math.max(legalMinDays(vacationRanges[index]), (Number(vacationRanges[index - 1]?.days) || 0) + 1);
  const newRangeMinDays = Math.max(
    legalMinDays({ monthsFrom: newRangeMinFrom }),
    (Number(vacationRanges.at(-1)?.days) || 0) + 1,
  );

  function updateNewRange(event) {
    const { name, value } = event.target;
    setNewRange((current) => ({ ...current, [name]: value }));
    setNewRangeErrors((current) => ({ ...current, [name]: "" }));
  }

  function stepNewRange(name, next) {
    setNewRange((current) => ({ ...current, [name]: String(next) }));
    setNewRangeErrors((current) => ({ ...current, [name]: "" }));
  }

  function invalidNewRange(event) {
    event.preventDefault();
    const { name } = event.target;
    setNewRangeErrors((current) => ({ ...current, [name]: stepperValidityMessage(event.target) }));
  }

  async function addVacationRange(event) {
    event.preventDefault();
    const years = Number(newRange.from);
    const from = years * 12;
    const days = Number(newRange.days);

    const errors = {
      from: !Number.isInteger(years) || years < newRangeMinYears ? `El mínimo aceptado es de ${newRangeMinYears}.` : "",
      days: !Number.isInteger(days) || days < newRangeMinDays ? `El mínimo aceptado es de ${newRangeMinDays}.` : "",
    };
    setNewRangeErrors(errors);
    if (errors.from || errors.days) {
      toast.error(
        errors.from
          ? `Revisá el tramo: los años de antigüedad deben ser ${newRangeMinYears} o más.`
          : `Revisá el tramo: debe tener al menos ${newRangeMinDays} días, más que el tramo anterior.`,
      );
      return;
    }

    const updatedRanges = [
      ...vacationRanges.map((range) => (range.id === openRange?.id ? { ...range, monthsTo: from } : range)),
      { id: Date.now(), monthsFrom: from, monthsTo: null, days },
    ];

    if (await persistRules({ ...rules, vacationRanges: updatedRanges }, "Tramo de vacaciones agregado.")) {
      setNewRange({ from: "", days: "" });
    }
  }

  // Al quitar un tramo propio, el anterior se extiende hasta donde terminaba.
  function removeVacationRange(removed) {
    const updatedRanges = vacationRanges
      .filter((range) => range.id !== removed.id)
      .map((range) => (range.monthsTo === removed.monthsFrom ? { ...range, monthsTo: removed.monthsTo } : range));
    persistRules({ ...rules, vacationRanges: updatedRanges }, "Tramo de vacaciones eliminado.");
  }

  function updateVacationRangeDays(rangeId, value) {
    setRangeDayErrors((current) => ({ ...current, [rangeId]: "" }));
    setVacationRanges((current) =>
      current.map((range) =>
        range.id === rangeId
          ? { ...range, days: value === "" ? "" : Number(value) }
          : range,
      ),
    );
    setNotice("");
  }

  function saveEmail(event) {
    event.preventDefault();
    setEmail(savedEmail);
    setNotice(
      "Al sistema se ingresa con el CUIL, no con el email. El email es donde llega la recuperación de contraseña y no se modifica desde aquí: si necesitás cambiarlo, pedíselo a tu empleador o al administrador del sistema.",
    );
  }

  async function updatePassword(event) {
    event.preventDefault();
    if (!currentPassword || !passwordIsValid || newPassword !== confirmPassword) {
      setNotice(
        "Ingresá tu contraseña actual, cumplí todos los requisitos y confirmá la nueva contraseña.",
      );
      return;
    }

    setSaving(true);
    setNotice("");
    try {
      await changePassword(newPassword, { currentPassword });
      setCurrentPassword("");
      setNewPassword("");
      setConfirmPassword("");
      toast.success("Contraseña actualizada.");
    } catch (error) {
      setNotice(error.message);
    } finally {
      setSaving(false);
    }
  }

  function discardEmailChanges() {
    setEmail(savedEmail);
    setNotice("");
  }

  async function updateProfilePhoto(event) {
    const file = event.target.files?.[0];
    event.target.value = "";
    if (!file) return;
    setUploadingPhoto(true);
    try {
      await uploadProfilePhoto(file);
      setProfilePhotoUrl(store.user?.avatarUrl);
      toast.success("Se guardó tu foto de perfil.");
    } catch (error) {
      toast.error(error.message);
    } finally {
      setUploadingPhoto(false);
    }
  }

  async function deleteProfilePhoto() {
    setUploadingPhoto(true);
    try {
      await removeProfilePhoto();
      setProfilePhotoUrl(undefined);
      toast.success("Se quitó tu foto de perfil.");
    } catch (error) {
      toast.error(error.message);
    } finally {
      setUploadingPhoto(false);
    }
  }

  return (
    <div className="flex min-h-screen bg-[#f5f7ff] font-sans text-slate-800 antialiased">
      <main className="min-w-0 flex-1 px-4 py-4 md:px-5">
        <div className="mx-auto max-w-[93.75rem]">
          <header className="mb-4">
            <nav
              aria-label="Ruta de navegación"
              className="mb-1 flex items-center gap-2 text-[0.5625rem] font-semibold uppercase tracking-wider text-slate-500"
            >
              <span>Operaciones &amp; RRHH</span>
              <span aria-hidden="true">&gt;</span>
              <span className="text-blue-700">Configuración</span>
            </nav>
            <h1 className="page-title">
              Configuración
            </h1>
            <p className="mt-1 text-xs text-slate-500">
              Administrá tus datos de usuario y preferencias.
            </p>
          </header>

          {notice && (
            <p
              aria-live="polite"
              className="mb-5 rounded-lg border border-blue-100 bg-blue-50 px-4 py-3 text-sm font-medium text-blue-800"
              role="status"
            >
              {notice}
            </p>
          )}

          <div className="space-y-8">
            {isCompany && (
              <section aria-label="Reglas de negocio">
                <SectionTitle icon="M4 6h16M4 12h16M4 18h16M8 3v6m8 3v6">
                  Configuración de Reglas de Negocio
                </SectionTitle>
                <div className="space-y-5 rounded-xl border border-slate-200/70 bg-white p-5 shadow-sm">
                  {/* «Guardar reglas generales» está debajo del régimen de vacaciones y apunta a este formulario con form= */}
                  <form id="business-rules-form" onSubmit={saveRules}>
                    <div className="mb-4 flex items-center justify-between gap-3">
                      <h3 className="text-sm font-bold tracking-tight text-slate-900">
                        Configuración de Franco, Vacaciones y Fichajes
                      </h3>
                      <InfoTooltip
                        id="rules-information"
                        items={[
                          {
                            content: (
                              <>
                                Desde la Ley 27.802, las vacaciones se pueden
                                fraccionar siempre que ningún tramo baje de{" "}
                                {VACATION_MIN_BLOCK} días corridos. Tomar el saldo
                                completo siempre se puede. Y cuando las asigna la
                                empresa rigen además los{" "}
                                {VACATION_EMPLOYER_NOTICE} días de aviso que manda
                                el artículo 154.
                              </>
                            ),
                          },
                          {
                            content: (
                              <>
                                El franco se pide y se asigna desde mañana en
                                adelante: el mínimo es un día y no puede bajarse,
                                porque el empleado ya está trabajando hoy. Las
                                vacaciones se cargan con {VACATION_BASE_NOTICE}{" "}
                                días de anticipación como base, más los que
                                agregues acá: hoy rigen{" "}
                                <strong className="text-slate-800">
                                  {vacationNoticeOf(rules)} días
                                </strong>
                                , tanto para la solicitud del empleado como para
                                la asignación directa.
                              </>
                            ),
                          },
                        ]}
                        label="Información sobre las reglas de francos, vacaciones y fichajes"
                        title="Información de francos, vacaciones y fichajes"
                      />
                    </div>
                    <div className="grid grid-cols-1 gap-5 md:grid-cols-3">
                      <label className="block text-[0.6875rem] font-semibold text-slate-700">
                        Francos por semana
                        <StepperInput
                          className={inputClassName}
                          error={ruleErrors.weeklyDaysOff}
                          id="rule-weeklyDaysOff"
                          label="francos por semana"
                          max={7}
                          min={MIN_WEEKLY_DAYS_OFF}
                          name="weeklyDaysOff"
                          onChange={updateRule}
                          onInvalid={invalidRule}
                          onStep={stepRule}
                          required
                          value={rules.weeklyDaysOff}
                          wrapperClassName="mt-2 block"
                        />
                      </label>
                      <label className="block text-[0.6875rem] font-semibold text-slate-700">
                        Días de aviso previo para franco
                        <StepperInput
                          className={inputClassName}
                          error={ruleErrors.daysOffNotice}
                          id="rule-daysOffNotice"
                          label="días de aviso previo para franco"
                          min={MIN_DAYS_OFF_NOTICE}
                          name="daysOffNotice"
                          onChange={updateRule}
                          onInvalid={invalidRule}
                          onStep={stepRule}
                          required
                          value={rules.daysOffNotice}
                          wrapperClassName="mt-2 block"
                        />
                      </label>
                      <label className="block text-[0.6875rem] font-semibold text-slate-700">
                        {`Días de aviso extra para vacaciones (sobre los ${VACATION_BASE_NOTICE} de base)`}
                        <StepperInput
                          className={inputClassName}
                          error={ruleErrors.vacationExtraNotice}
                          id="rule-vacationExtraNotice"
                          label="días de aviso extra para vacaciones"
                          min={0}
                          name="vacationExtraNotice"
                          onChange={updateRule}
                          onInvalid={invalidRule}
                          onStep={stepRule}
                          required
                          value={rules.vacationExtraNotice}
                          wrapperClassName="mt-2 block"
                        />
                      </label>
                    </div>
                    <div className="mt-5 grid grid-cols-1 gap-5 md:grid-cols-3">
                      <label className="block text-[0.6875rem] font-semibold text-slate-700">
                        Tramo mínimo de vacaciones (días)
                        <StepperInput
                          className={inputClassName}
                          error={ruleErrors.vacationMinBlock}
                          id="rule-vacationMinBlock"
                          label="tramo mínimo de vacaciones"
                          max={30}
                          min={VACATION_MIN_BLOCK}
                          name="vacationMinBlock"
                          onChange={updateRule}
                          onInvalid={invalidRule}
                          onStep={stepRule}
                          required
                          value={rules.vacationMinBlock}
                          wrapperClassName="mt-2 block"
                        />
                      </label>
                    </div>
                    <fieldset aria-labelledby="backlog-legend" className="mt-5 space-y-2">
                      <legend className="mb-2 flex w-full items-center justify-between gap-3 text-sm font-bold tracking-tight text-slate-900">
                        <span id="backlog-legend">Francos adeudados</span>
                        <InfoTooltip
                          id="backlog-information"
                          items={[
                            {
                              heading: "Acumular desde:",
                              content:
                                "Sin fecha, los francos adeudados se cuentan desde la fecha de ingreso de cada empleado. Poné una fecha si empezaste a usar el sistema después de haber contratado a tu personal y no querés arrastrar lo anterior.",
                            },
                            {
                              heading: "Descansos mínimos:",
                              content:
                                "Si está activo, no se pueden asignar horarios con turnos que no dejen ese descanso. Desactivalo solo si la actividad tiene un régimen de jornada propio.",
                            },
                          ]}
                          label="Información sobre francos adeudados y descansos mínimos"
                          title="Información de francos adeudados"
                        />
                      </legend>
                      <div className="w-fit">
                        <label className={labelClass} htmlFor="days-off-backlog-from">
                          Acumular desde
                        </label>
                        <DateField
                          className={fieldClass}
                          id="days-off-backlog-from"
                          name="daysOffBacklogFrom"
                          onChange={(event) => stepRule("daysOffBacklogFrom", event.target.value || null)}
                          value={rules.daysOffBacklogFrom ?? ""}
                        />
                      </div>
                      <label className="flex items-start gap-2 text-[0.625rem] text-slate-700">
                        <input
                          checked={rules.daysOffBacklogExpires !== false}
                          className="mt-0.5 rounded border-slate-300 text-blue-700 focus:ring-blue-500"
                          onChange={(event) => {
                            setRules((current) => ({ ...current, daysOffBacklogExpires: event.target.checked }));
                            setNotice("");
                          }}
                          type="checkbox"
                        />
                        <span>
                          Los francos adeudados caducan pasada la ventana del
                          artículo 207. Si lo desactivás, la deuda se arrastra
                          sin vencimiento.
                        </span>
                      </label>
                    </fieldset>
                    <fieldset className="mt-5 space-y-2">
                      <legend className="mb-2 text-[0.6875rem] font-semibold text-slate-700">
                        Descansos mínimos
                      </legend>
                      <label className="flex items-start gap-2 text-[0.625rem] text-slate-700">
                        <input
                          checked={rules.enforceRestLimits !== false}
                          className="mt-0.5 rounded border-slate-300 text-blue-700 focus:ring-blue-500"
                          onChange={(event) => {
                            setRules((current) => ({ ...current, enforceRestLimits: event.target.checked }));
                            setNotice("");
                          }}
                          type="checkbox"
                        />
                        <span>
                          Exigir las 12 horas entre jornadas y las 35 de
                          descanso semanal del artículo 198
                        </span>
                      </label>
                    </fieldset>
                    <fieldset aria-labelledby="clock-in-legend" className="mt-5 space-y-2">
                      <legend className="mb-2 flex w-full items-center justify-between gap-3 text-sm font-bold tracking-tight text-slate-900">
                        <span id="clock-in-legend">Fichajes</span>
                        <InfoTooltip
                          id="clock-in-information"
                          items={[
                            {
                              heading: "Registro del empleado:",
                              content:
                                "Si se desactiva, el botón \"Registrar entrada\" no aparece y solo el empleador carga los fichajes.",
                            },
                          ]}
                          label="Información sobre los fichajes"
                          title="Información de fichajes"
                        />
                      </legend>
                      <label className="flex items-center gap-2 text-[0.625rem] text-slate-700">
                        <input
                          checked={rules.employeeSelfClockIn !== false}
                          className="rounded border-slate-300 text-blue-700 focus:ring-blue-500"
                          id="employee-self-clock-in"
                          onChange={(event) => {
                            setRules((current) => ({ ...current, employeeSelfClockIn: event.target.checked }));
                            setNotice("");
                          }}
                          type="checkbox"
                        />
                        Los empleados registran su entrada y salida desde su panel
                      </label>
                    </fieldset>
                  </form>

                  <div className="border-t border-slate-100 pt-5">
                    <div className="mb-4 flex items-center justify-between gap-3">
                      <h3 className="text-sm font-bold text-slate-900">
                        Régimen de vacaciones por antigüedad
                      </h3>
                      <InfoTooltip
                        id="vacation-ranges-information"
                        items={[
                          {
                            content:
                              "Días corridos concedidos de acuerdo con la antigüedad, medida al 31 de diciembre del año de la licencia. Los tramos nuevos se cargan en años (se guardan en meses) y se encadenan: cada uno empieza donde termina el anterior. Los cuatro tramos del artículo 150 de la Ley 20.744 (14, 21, 28 y 35 días) son fijos: no se eliminan y sus días solo pueden aumentarse. Cada tramo debe tener más días que el anterior. Después de los 20 años se pueden agregar tramos propios.",
                          },
                          {
                            content:
                              "Quien ingresó hasta el 1 de julio inclusive recibe los días completos de su tramo. Si ingresó después y no trabajó al menos la mitad de los días hábiles del año, no recibe la licencia completa sino un día por cada veinte trabajados, como establecen los artículos 151 y 153. El sistema lo aplica solo.",
                          },
                        ]}
                        label="Información sobre el régimen de vacaciones por antigüedad"
                        title="Información del régimen de vacaciones"
                      />
                    </div>
                    <div className="overflow-x-auto rounded-lg border border-slate-100">
                      <table className="hr-data-table w-full min-w-[38.75rem] text-left text-xs">
                        <thead className="bg-[#edf4ff] text-[0.625rem] uppercase tracking-wide text-slate-600">
                          <tr>
                            <th className="px-4 py-3" scope="col">Tramo</th>
                            <th className="px-4 py-3" scope="col">Antigüedad</th>
                            <th className="px-4 py-3" scope="col">En meses</th>
                            <th className="px-4 py-3" scope="col">Días de vacaciones</th>
                            <th className="px-4 py-3 text-right" scope="col">Acción</th>
                          </tr>
                        </thead>
                        <tbody className="divide-y divide-slate-100">
                          {vacationRanges.map((range, index) => (
                            <tr className="hover:bg-slate-50" key={range.id}>
                              <td className="px-4 py-3 font-bold text-blue-800">
                                Tramo {index + 1}
                              </td>
                              <td className="px-4 py-3">{rangeLabel(range)}</td>
                              <td className="px-4 py-3 text-slate-500">
                                {range.monthsTo === null
                                  ? `más de ${range.monthsFrom}`
                                  : `${range.monthsFrom} a ${range.monthsTo}`}
                              </td>
                              <td className="px-4 py-3">
                                <label className="inline-flex items-center gap-2">
                                  <span className="sr-only">
                                    Días de vacaciones para tramo {index + 1}
                                  </span>
                                  <StepperInput
                                    className="w-20 rounded-md border border-slate-200 px-2 py-1 text-center text-xs font-semibold focus:border-blue-500 focus:outline-none focus:ring-1 focus:ring-blue-500"
                                    error={rangeDayErrors[range.id]}
                                    id={`vacation-range-${range.id}-days`}
                                    label={`días de vacaciones del tramo ${index + 1}`}
                                    max={rangeMaxDays(index)}
                                    min={rangeMinDays(index)}
                                    name={`range-${range.id}`}
                                    onChange={(event) => updateVacationRangeDays(range.id, event.target.value)}
                                    onStep={(_, next) => updateVacationRangeDays(range.id, next)}
                                    required
                                    value={range.days}
                                    wrapperClassName="inline-block w-20"
                                  />
                                  <span>días corridos</span>
                                </label>
                              </td>
                              <td className="px-4 py-3 text-right">
                                {isLegalRange(range) ? (
                                  <span className="text-[0.625rem] font-semibold text-slate-400">Art. 150</span>
                                ) : (
                                  <button
                                    aria-label={`Eliminar tramo ${index + 1}`}
                                    className="text-slate-400 transition-colors hover:text-red-600"
                                    disabled={saving}
                                    onClick={() => removeVacationRange(range)}
                                    type="button"
                                  >
                                    <Icon
                                      className="h-4 w-4"
                                      path="M6 7h12m-10 0V5h8v2m-7 0v12m6-12v12M5 7l1 14h12l1-14"
                                    />
                                  </button>
                                )}
                              </td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    </div>
                    <form
                      className="mt-4 flex flex-col gap-3 sm:flex-row sm:items-end sm:justify-between"
                      onSubmit={addVacationRange}
                    >
                      <div className="grid grid-cols-2 items-end gap-3 sm:flex sm:flex-wrap">
                        <label className="block text-[0.6875rem] font-semibold text-slate-700">
                          Más de (años de antigüedad)
                          <StepperInput
                            className={smallInputClassName}
                            error={newRangeErrors.from}
                            id="new-range-from"
                            label="años de antigüedad desde los que rige el tramo nuevo"
                            min={newRangeMinYears}
                            name="from"
                            onChange={updateNewRange}
                            onInvalid={invalidNewRange}
                            onStep={stepNewRange}
                            required
                            value={newRange.from}
                            wrapperClassName="mt-2 block w-full sm:w-20"
                          />
                        </label>
                        <label className="block text-[0.6875rem] font-semibold text-slate-700">
                          Días
                          <StepperInput
                            className={smallInputClassName}
                            error={newRangeErrors.days}
                            id="new-range-days"
                            label="días del tramo nuevo"
                            min={newRangeMinDays}
                            name="days"
                            onChange={updateNewRange}
                            onInvalid={invalidNewRange}
                            onStep={stepNewRange}
                            required
                            value={newRange.days}
                            wrapperClassName="mt-2 block w-full sm:w-20"
                          />
                        </label>
                      </div>
                      <button
                        className="inline-flex items-center gap-1.5 rounded-lg bg-blue-800 px-3.5 py-1.5 text-[0.5625rem] font-bold text-white transition-colors hover:bg-blue-900"
                        type="submit"
                      >
                        <PlusIcon />
                        Añadir tramo
                      </button>
                    </form>
                    <div className="-mx-5 mt-5 flex flex-col gap-3 border-y border-slate-200 bg-slate-50 px-5 py-3 sm:flex-row sm:items-center sm:justify-between">
                      <p className="text-[0.6875rem] text-slate-600">
                        Guarda la configuración de francos, vacaciones y fichajes, y los días de cada tramo.
                      </p>
                      <button
                        aria-busy={savingRules}
                        className="inline-flex items-center gap-1.5 rounded-lg border border-blue-200 bg-blue-50 px-3.5 py-1.5 text-[0.5625rem] font-bold text-blue-800 transition-colors hover:bg-blue-100 disabled:opacity-60"
                        disabled={saving}
                        form="business-rules-form"
                        type="submit"
                      >
                        {savingRules && (
                          <span
                            aria-hidden="true"
                            className="h-2.5 w-2.5 animate-spin rounded-full border-2 border-blue-200 border-t-blue-700"
                          />
                        )}
                        {savingRules ? "Guardando reglas generales" : "Guardar reglas generales"}
                      </button>
                    </div>
                  </div>
                  <CompanyHolidays disabled={saving} onNotice={setNotice} />

                  <div className="border-t border-slate-200 pt-6">
                    <SectionTitle>
                      Tipos de Turnos
                    </SectionTitle>
                <form
                  onSubmit={saveConfiguredShiftTypes}
                >
                  <p className="mb-4 text-[0.625rem] text-slate-500">
                    Configurá el nombre y el rango horario de cada turno. La
                    asignación semanal utiliza estos horarios.
                  </p>
                  <div className="overflow-x-auto rounded-lg border border-slate-100">
                    <table className="hr-data-table w-full min-w-[40.625rem] text-left text-xs">
                      <thead className="bg-[#edf4ff] text-[0.625rem] uppercase tracking-wide text-slate-600">
                        <tr>
                          <th className="px-4 py-3" scope="col">Tipo de turno</th>
                          <th className="px-4 py-3" scope="col">Desde</th>
                          <th className="px-4 py-3" scope="col">Hasta</th>
                          <th className="px-4 py-3 text-right" scope="col">Acción</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-100">
                        {shiftTypes.map((shift) => (
                          <tr className="hover:bg-slate-50" key={shift.id}>
                            <td className="px-4 py-3">
                              <label className="sr-only" htmlFor={`shift-name-${shift.id}`}>
                                Nombre del turno
                              </label>
                              <input
                                className="w-full rounded-md border border-slate-200 px-3 py-1.5 text-[0.625rem] font-semibold text-slate-800 focus:border-blue-500 focus:outline-none focus:ring-1 focus:ring-blue-500"
                                id={`shift-name-${shift.id}`}
                                onChange={(event) =>
                                  updateShiftType(shift.id, "name", event.target.value)
                                }
                                required
                                value={shift.name}
                              />
                            </td>
                            <td className="px-4 py-3">
                              <label className="sr-only" htmlFor={`shift-start-${shift.id}`}>
                                Hora de inicio
                              </label>
                              <TimeField
                                className="rounded-md border border-slate-200 px-3 py-1.5 text-[0.625rem] text-slate-800 focus:border-blue-500 focus:outline-none focus:ring-1 focus:ring-blue-500"
                                id={`shift-start-${shift.id}`}
                                onChange={(event) =>
                                  updateShiftType(shift.id, "start", event.target.value)
                                }
                                required
                                value={shift.start}
                              />
                            </td>
                            <td className="px-4 py-3">
                              <label className="sr-only" htmlFor={`shift-end-${shift.id}`}>
                                Hora de finalización
                              </label>
                              <TimeField
                                className="rounded-md border border-slate-200 px-3 py-1.5 text-[0.625rem] text-slate-800 focus:border-blue-500 focus:outline-none focus:ring-1 focus:ring-blue-500"
                                id={`shift-end-${shift.id}`}
                                onChange={(event) =>
                                  updateShiftType(shift.id, "end", event.target.value)
                                }
                                required
                                value={shift.end}
                              />
                            </td>
                            <td className="px-4 py-3 text-right">
                              <button
                                aria-label={`Eliminar ${shift.name}`}
                                className="text-slate-400 transition-colors hover:text-red-600 disabled:cursor-not-allowed disabled:opacity-40"
                                disabled={shiftTypes.length <= 1}
                                onClick={() => removeShiftType(shift.id)}
                                type="button"
                              >
                                <Icon
                                  className="h-4 w-4"
                                  path="M6 7h12m-10 0V5h8v2m-7 0v12m6-12v12M5 7l1 14h12l1-14"
                                />
                              </button>
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                  <div className="mt-5 flex flex-col gap-4 border-t border-slate-100 pt-5">
                    <h3 className="text-sm font-bold text-slate-900">
                      Agregar tipo de turno
                    </h3>
                    <div className="grid grid-cols-1 gap-4 sm:grid-cols-3">
                      <FormField
                        label="Nombre"
                        onChange={(event) =>
                          setNewShiftType((current) => ({
                            ...current,
                            name: event.target.value,
                          }))
                        }
                        required
                        value={newShiftType.name}
                      />
                      <FormField
                        label="Desde"
                        onChange={(event) =>
                          setNewShiftType((current) => ({
                            ...current,
                            start: event.target.value,
                          }))
                        }
                        required
                        type="time"
                        value={newShiftType.start}
                      />
                      <FormField
                        label="Hasta"
                        onChange={(event) =>
                          setNewShiftType((current) => ({
                            ...current,
                            end: event.target.value,
                          }))
                        }
                        required
                        type="time"
                        value={newShiftType.end}
                      />
                    </div>
                    <div className="flex flex-wrap justify-end gap-2">
                      <button
                        className="rounded-lg border border-blue-200 bg-blue-50 px-3.5 py-1.5 text-[0.5625rem] font-bold text-blue-800 transition-colors hover:bg-blue-100"
                        type="submit"
                      >
                        Guardar tipos de turnos
                      </button>
                      <button
                        className="inline-flex items-center gap-1.5 rounded-lg bg-blue-800 px-3.5 py-1.5 text-[0.5625rem] font-bold text-white transition-colors hover:bg-blue-900"
                        onClick={addShiftType}
                        type="button"
                      >
                        <PlusIcon />
                        Agregar tipo
                      </button>
                    </div>
                    <p className="text-[0.6875rem] text-slate-500">
                      Los tipos de turnos se guardan en la base de datos y están
                      disponibles al asignar horarios.
                    </p>
                  </div>
                </form>
                  </div>
                </div>
              </section>
            )}

            {isCompany && (
              <section aria-label="Estructura de la empresa" className="mb-6">
                <SectionTitle icon="M3 21h18M5 21V7l8-4v18M19 21V11l-6-4M9 9v.01M9 12v.01M9 15v.01M9 18v.01">
                  Estructura de la empresa
                </SectionTitle>
                <div className="rounded-xl border border-slate-200/70 bg-white p-5 shadow-sm">
                  <p className="mb-3 text-[0.625rem] text-slate-500">
                    Puestos, áreas y sucursales que se ofrecen al dar de alta o editar empleados.
                  </p>
                  <CompanyCatalogs />
                </div>
              </section>
            )}

            <section aria-label="Configuración de usuario">
              <SectionTitle icon="M16 21v-2a4 4 0 00-4-4H8a4 4 0 00-4 4v2m6-10a4 4 0 100-8 4 4 0 000 8zm7-5h6m-3-3v6">
                Datos de Usuario
              </SectionTitle>
              {usesProfilePhoto && (
                <div className="mb-6 flex flex-wrap items-center gap-4 rounded-xl border border-slate-200/70 bg-white p-5 shadow-sm">
                  {profilePhotoUrl ? (
                    <img
                      alt={`Foto de perfil de ${user.name}`}
                      className="h-16 w-16 rounded-full object-cover"
                      src={profilePhotoUrl}
                    />
                  ) : (
                    <span
                      aria-hidden="true"
                      className="flex h-16 w-16 items-center justify-center rounded-full bg-blue-600 text-lg font-bold text-white"
                    >
                      {store.user?.initials}
                    </span>
                  )}
                  <div className="min-w-[12rem] flex-1">
                    <h3 className="text-sm font-bold text-slate-900">
                      Foto de perfil
                    </h3>
                    <p className="mt-1 text-[0.625rem] text-slate-500">
                      PNG, JPEG o WEBP. Se recorta en cuadrado y se ve en el menú y en las listas de tu empresa.
                    </p>
                  </div>
                  <input
                    accept="image/png,image/jpeg,image/webp,.png,.jpg,.jpeg,.webp"
                    className="sr-only"
                    onChange={updateProfilePhoto}
                    ref={profilePhotoInput}
                    type="file"
                  />
                  <div className="flex gap-2">
                    {profilePhotoUrl && (
                      <button
                        className="rounded-lg border border-slate-200 bg-white px-3.5 py-1.5 text-[0.5625rem] font-bold text-slate-600 transition-colors hover:bg-slate-50 disabled:opacity-60"
                        disabled={uploadingPhoto}
                        onClick={deleteProfilePhoto}
                        type="button"
                      >
                        Quitar foto
                      </button>
                    )}
                    <button
                      className="rounded-lg border border-blue-200 bg-blue-50 px-3.5 py-1.5 text-[0.5625rem] font-bold text-blue-800 transition-colors hover:bg-blue-100 disabled:opacity-60"
                      disabled={uploadingPhoto}
                      onClick={() => profilePhotoInput.current?.click()}
                      type="button"
                    >
                      {uploadingPhoto ? "Guardando..." : profilePhotoUrl ? "Cambiar foto" : "Subir foto"}
                    </button>
                  </div>
                </div>
              )}

              <div className="grid grid-cols-1 gap-6 rounded-xl border border-slate-200/70 bg-white p-5 shadow-sm lg:grid-cols-2">
                <form className="space-y-4" onSubmit={saveEmail}>
                  <div className="mb-5 flex items-center gap-2">
                    <Icon
                      className="h-4 w-4 text-blue-700"
                      path="M4 6h16v12H4zM4 7l8 6 8-6"
                    />
                    <h3 className="text-sm font-bold text-slate-900">
                      Email de usuario
                    </h3>
                  </div>
                  <FormField
                    autoComplete="email"
                    label="Email"
                    readOnly
                    type="email"
                    value={email}
                  />
                  <p className="text-[0.625rem] text-slate-500">
                    Es tu usuario para ingresar y para recuperar la contraseña. Lo
                    modifica el empleador o el administrador del sistema.
                  </p>
                </form>

                <form className="space-y-4" onSubmit={updatePassword}>
                  <div className="mb-5 flex items-center gap-2">
                    <Icon
                      className="h-4 w-4 text-blue-700"
                      path="M12 15v2m-6 4h12a2 2 0 002-2v-7a2 2 0 00-2-2H6a2 2 0 00-2 2v7a2 2 0 002 2zm10-11V7a4 4 0 00-8 0v4h8z"
                    />
                    <h3 className="text-sm font-bold text-slate-900">
                      Credenciales y Seguridad
                    </h3>
                  </div>
                  <FormField
                    autoComplete="current-password"
                    label="Contraseña actual"
                    onChange={(event) => setCurrentPassword(event.target.value)}
                    required
                    type="password"
                    value={currentPassword}
                  />
                  <FormField
                    autoComplete="new-password"
                    label="Nueva contraseña"
                    onChange={(event) => setNewPassword(event.target.value)}
                    required
                    type="password"
                    value={newPassword}
                  />
                  <FormField
                    autoComplete="new-password"
                    label="Confirmar nueva contraseña"
                    onChange={(event) => setConfirmPassword(event.target.value)}
                    required
                    type="password"
                    value={confirmPassword}
                  />
                  {confirmPassword && newPassword !== confirmPassword && (
                    <p className="text-xs font-medium text-red-600" role="alert">
                      Las contraseñas no coinciden.
                    </p>
                  )}
                  <div className="flex flex-wrap gap-2 pt-1">
                    <PasswordRequirement valid={passwordRequirements.length}>
                      8+ caracteres
                    </PasswordRequirement>
                    <PasswordRequirement valid={passwordRequirements.symbol}>
                      1 símbolo
                    </PasswordRequirement>
                  </div>
                  <div className="flex justify-end border-t border-slate-100 pt-4">
                    <button
                      className="rounded-lg bg-blue-800 px-3.5 py-1.5 text-[0.5625rem] font-bold text-white transition-colors hover:bg-blue-900"
                      type="submit"
                    >
                      Actualizar contraseña
                    </button>
                  </div>
                </form>
              </div>
            </section>
          </div>
        </div>
      </main>
    </div>
  );
}

export default function Configuration({ userType = "company" }) {
  if (userType === "admin") return <AdminConfiguration />;
  return <ParticipantConfiguration userType={userType} />;
}
