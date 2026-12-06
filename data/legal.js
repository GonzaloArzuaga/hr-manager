// Reglas que fija la Ley 20.744 y que, por eso, no son configurables por la
// empresa. Este módulo no depende de ningún otro para que lo pueda usar
// cualquier parte de la aplicación sin generar importaciones circulares.
//
// La base de datos aplica exactamente estas mismas reglas y es la que decide:
// lo de acá sirve para que la interfaz muestre los mismos números sin ir y
// volver al servidor.

// Las vacaciones se cargan con dos semanas de anticipación como mínimo. Cada
// empresa puede exigir más días, nunca menos.
export const VACATION_BASE_NOTICE = 14;

// Un franco se pide o se asigna desde mañana en adelante: el empleado ya está
// trabajando el día en que lo pediría.
export const MIN_DAYS_OFF_NOTICE = 1;

// Edad mínima para celebrar un contrato de trabajo (artículo 32).
export const MIN_HIRING_AGE = 18;

function parseDate(value) {
  if (!value) return null;
  const date = value instanceof Date ? value : new Date(`${value}T00:00:00`);
  return Number.isNaN(date.getTime()) ? null : date;
}

// Suma meses a una fecha sin desbordar al mes siguiente: al 31 de enero más
// un mes le corresponde el 28 o el 29 de febrero, no el 2 o 3 de marzo.
export function addMonths(date, months) {
  const result = new Date(date.getFullYear(), date.getMonth() + months, 1);
  const lastDay = new Date(result.getFullYear(), result.getMonth() + 1, 0).getDate();
  result.setDate(Math.min(date.getDate(), lastDay));
  return result;
}

// Antigüedad en años y meses cumplidos, para mostrarla en pantalla.
export function seniorityParts(hireDate, at = new Date()) {
  const hired = parseDate(hireDate);
  if (!hired || at < hired) return { years: 0, months: 0, totalMonths: 0 };
  let totalMonths =
    (at.getFullYear() - hired.getFullYear()) * 12 + (at.getMonth() - hired.getMonth());
  if (at.getDate() < hired.getDate()) totalMonths -= 1;
  if (totalMonths < 0) totalMonths = 0;
  return { years: Math.floor(totalMonths / 12), months: totalMonths % 12, totalMonths };
}

// Antigüedad escrita para una pantalla: "5 años y 3 meses".
export function seniorityLabel(hireDate, at = new Date()) {
  const { years, months } = seniorityParts(hireDate, at);
  const partes = [];
  if (years) partes.push(`${years} ${years === 1 ? "año" : "años"}`);
  if (months) partes.push(`${months} ${months === 1 ? "mes" : "meses"}`);
  if (!partes.length) return "menos de un mes";
  return partes.join(" y ");
}

// Días hábiles, de lunes a viernes, entre dos fechas inclusive. No contempla
// los feriados nacionales: el sistema no lleva calendario de feriados, así que
// se cuentan como hábiles. El artículo 152 los computa como trabajados, de
// modo que la diferencia nunca perjudica al empleado.
function workdaysBetween(from, to) {
  if (to < from) return 0;
  let count = 0;
  const cursor = new Date(from.getFullYear(), from.getMonth(), from.getDate());
  while (cursor <= to) {
    const day = cursor.getDay();
    if (day >= 1 && day <= 5) count += 1;
    cursor.setDate(cursor.getDate() + 1);
  }
  return count;
}

// Días de vacaciones que corresponden según la antigüedad al 31 de diciembre
// del año indicado.
//
// Los tramos se expresan en meses. Un tramo cubre la antigüedad mayor a
// monthsFrom meses y hasta monthsTo meses inclusive, medida sobre la fecha
// exacta; el primer tramo, con monthsFrom en cero, incluye también el propio
// día de ingreso. Con la escala del artículo 150, cinco años exactos quedan en
// el primer tramo y cinco años y un día, en el segundo.
export function vacationDaysFor(hireDate, vacationRanges, year = new Date().getFullYear()) {
  const hired = parseDate(hireDate);
  if (!hired) return 0;

  const cutoff = new Date(year, 11, 31);
  if (hired > cutoff) return 0;

  // Artículo 150: la antigüedad se computa al 31 de diciembre del año al que
  // correspondan las vacaciones.
  const matching = (vacationRanges ?? [])
    .filter((range) => {
      const from = range.monthsFrom ?? 0;
      const to = range.monthsTo ?? null;
      const afterFrom = from === 0 || cutoff > addMonths(hired, from);
      const beforeTo = to === null || cutoff <= addMonths(hired, to);
      return afterFrom && beforeTo;
    })
    .sort((a, b) => (b.monthsFrom ?? 0) - (a.monthsFrom ?? 0));

  const days = matching[0]?.days ?? 0;
  if (!days) return 0;

  // Quien ingresó hasta el 1 de julio inclusive recibe la licencia completa.
  // Después, rige el artículo 151: la mitad, como mínimo, de los días hábiles
  // del año calendario.
  if (hired <= new Date(year, 6, 1)) return days;
  const yearStart = new Date(year, 0, 1);
  const start = hired > yearStart ? hired : yearStart;
  const worked = workdaysBetween(start, cutoff);
  const total = workdaysBetween(yearStart, cutoff);
  if (worked * 2 >= total) return days;

  // Artículo 153: un día de descanso por cada veinte de trabajo efectivo.
  return Math.floor(worked / 20);
}

// ¿Tiene la edad mínima para ser contratado en la fecha de ingreso indicada?
export function hasMinimumHiringAge(birthDate, hireDate) {
  const born = parseDate(birthDate);
  const hired = parseDate(hireDate);
  if (!born || !hired) return true;
  return hired >= addMonths(born, MIN_HIRING_AGE * 12);
}

// Error de edad mínima para marcar los campos de fecha. Con las dos fechas
// cargadas, el error es de las dos. Con solo el nacimiento, se avisa si hoy es
// menor: el alta se acepta igual si el ingreso es posterior a sus 18 años.
// Devuelve null o { fields: [...nombres de campo], message }.
export function hiringAgeError(birthDate, hireDate, today = new Date()) {
  const born = parseDate(birthDate);
  if (!born) return null;
  const adult = addMonths(born, MIN_HIRING_AGE * 12);
  const adultLabel = `${String(adult.getDate()).padStart(2, "0")}/${String(adult.getMonth() + 1).padStart(2, "0")}/${adult.getFullYear()}`;
  const hired = parseDate(hireDate);
  if (hired) {
    return hired >= adult
      ? null
      : {
          fields: ["birthDate", "hireDate"],
          message: `El empleado debe tener ${MIN_HIRING_AGE} años cumplidos a su fecha de ingreso: los cumple el ${adultLabel}.`,
        };
  }
  return today >= adult
    ? null
    : {
        fields: ["birthDate"],
        message: `La fecha de nacimiento es inválida, la edad del empleado es menor a ${MIN_HIRING_AGE}.`,
      };
}

// --------------------------------------------------------------------------
// Ley 27.802 de Modernización Laboral, publicada el 6 de marzo de 2026
// Escala del artículo 150 en meses. Toda empresa la tiene: no se eliminan, sus
// límites son fijos y los días solo pueden subir. Después de los 240 meses la
// empresa puede agregar tramos propios. La base lo impone con
// vacation_ranges_legal (actualizacion_v13_tramos_legales.sql).
export const LEGAL_VACATION_RANGES = [
  { monthsFrom: 0, monthsTo: 60, minDays: 14 },
  { monthsFrom: 60, monthsTo: 120, minDays: 21 },
  { monthsFrom: 120, monthsTo: 240, minDays: 28 },
  { monthsFrom: 240, monthsTo: null, minDays: 35 },
];
export const LAST_LEGAL_RANGE_FROM = 240;

// Días mínimos de un tramo: los de su tramo legal, o 35 si es propio de la
// empresa (todos empiezan después de los 20 años).
export function legalMinDays(range) {
  return LEGAL_VACATION_RANGES.find((legal) => legal.monthsFrom === range.monthsFrom)?.minDays ?? 35;
}

export function isLegalRange(range) {
  return range.monthsFrom <= LAST_LEGAL_RANGE_FROM;
}

// Completa la escala guardada con los cuatro tramos legales: el que falta toma
// los días que la empresa daba en esa antigüedad, nunca menos que el mínimo, y
// se conservan los tramos propios posteriores a los 20 años, encadenados. Los
// tramos agregados llevan id de texto, así que al guardar se insertan.
export function withLegalRanges(ranges) {
  const extras = ranges
    .filter((range) => range.monthsFrom > LAST_LEGAL_RANGE_FROM)
    .sort((a, b) => a.monthsFrom - b.monthsFrom);
  const daysAt = (months) =>
    ranges
      .filter((range) => range.monthsFrom <= months && (range.monthsTo === null || range.monthsTo > months))
      .sort((a, b) => b.monthsFrom - a.monthsFrom)[0]?.days ?? 0;
  const legal = LEGAL_VACATION_RANGES.map((legalRange) => {
    const stored = ranges.find((range) => range.monthsFrom === legalRange.monthsFrom);
    return {
      id: stored?.id ?? `legal-${legalRange.monthsFrom}`,
      monthsFrom: legalRange.monthsFrom,
      monthsTo: legalRange.monthsTo ?? extras[0]?.monthsFrom ?? null,
      days: Math.max(legalRange.minDays, stored?.days ?? daysAt(legalRange.monthsFrom)),
    };
  });
  return [...legal, ...extras.map((range, index) => ({ ...range, monthsTo: extras[index + 1]?.monthsFrom ?? null }))];
}

// --------------------------------------------------------------------------
// Reemplazó el artículo 154: el aviso del empleador bajó de 45 a 30 días y
// las vacaciones se pueden fraccionar en tramos de al menos 7 días corridos.
// También modificó el 198, que exige 12 horas de descanso entre jornadas y
// 35 horas de descanso semanal.

// Tramo mínimo de las vacaciones fraccionadas.
export const VACATION_MIN_BLOCK = 7;

// Días con que el empleador debe notificar el inicio de las vacaciones.
export const VACATION_EMPLOYER_NOTICE = 30;

// Horas mínimas de descanso entre el fin de una jornada y el inicio de la
// siguiente, y de descanso semanal.
export const MIN_REST_BETWEEN_SHIFTS = 12;
export const MIN_WEEKLY_REST = 35;

// Mínimo de francos por semana. Con cero no hay forma de llegar a las 35
// horas de descanso semanal.
export const MIN_WEEKLY_DAYS_OFF = 1;

// Dígito verificador del CUIL y del CUIT. Es la misma cuenta que hace la base
// de datos; acá sirve para avisar en el formulario antes de enviar nada.
const PESOS_CUIL = [5, 4, 3, 2, 7, 6, 5, 4, 3, 2];

export function cuilValido(valor) {
  const cuil = String(valor ?? "").replace(/\D/g, "");
  if (!/^\d{11}$/.test(cuil)) return false;
  const suma = PESOS_CUIL.reduce(
    (total, peso, indice) => total + Number(cuil[indice]) * peso,
    0,
  );
  const resto = 11 - (suma % 11);
  // Un verificador de diez no existe: ese número no es válido.
  if (resto === 10) return false;
  const digito = resto === 11 ? 0 : resto;
  return digito === Number(cuil[10]);
}

// ¿El período cae fuera del 1 de octubre al 30 de abril? Con la Ley 27.802 se
// pueden acordar otras fechas, así que esto avisa, no impide.
export function vacationOutsideSeason(startDate, endDate) {
  const inicio = parseDate(startDate);
  const fin = parseDate(endDate);
  if (!inicio || !fin) return false;
  const fueraDeEpoca = (fecha) => {
    const mes = fecha.getMonth() + 1;
    return mes >= 5 && mes <= 9;
  };
  return fueraDeEpoca(inicio) || fueraDeEpoca(fin);
}

// Duración de un turno en horas, contemplando los que cruzan la medianoche.
export function shiftDurationHours(startsAt, endsAt) {
  const aMinutos = (hora) => {
    const [h, m] = String(hora ?? "").split(":").map(Number);
    return Number.isFinite(h) && Number.isFinite(m) ? h * 60 + m : null;
  };
  const inicio = aMinutos(startsAt);
  const fin = aMinutos(endsAt);
  if (inicio === null || fin === null) return null;
  const minutos = fin > inicio ? fin - inicio : fin + 24 * 60 - inicio;
  return Math.round((minutos / 60) * 100) / 100;
}

// Motivo por el que un turno no respeta los descansos del artículo 198, o
// null si los respeta. Misma cuenta que hace la base de datos.
export function restProblem({ startsAt, endsAt, weeklyDaysOff }) {
  const horas = shiftDurationHours(startsAt, endsAt);
  if (horas === null) return null;
  const pausa = 24 - horas;
  if (pausa < MIN_REST_BETWEEN_SHIFTS) {
    return `El turno dura ${horas} horas, así que entre una jornada y la siguiente quedan ${pausa}. El artículo 198 exige ${MIN_REST_BETWEEN_SHIFTS}.`;
  }
  const semanal = (weeklyDaysOff ?? 1) * 24 + pausa;
  if (semanal < MIN_WEEKLY_REST) {
    return `Con ${weeklyDaysOff} franco(s) por semana y un turno de ${horas} horas, el descanso semanal queda en ${semanal} horas. El artículo 198 exige ${MIN_WEEKLY_REST}.`;
  }
  return null;
}
