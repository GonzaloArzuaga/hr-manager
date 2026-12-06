import React, { useEffect, useState } from "react";
import { fetchHolidaysWorked } from "../../../lib/api";
import { toDisplayDate, toTime } from "../../../lib/format";

// Artículo 166 de la Ley 20.744: quien trabaja un feriado cobra la
// remuneración normal más otra igual, es decir el día con el 100 % de
// recargo. El sistema no liquida sueldos, así que lo que hace es identificar
// esos días para que la liquidación los tome.

function rango(meses) {
  const hasta = new Date();
  const desde = new Date();
  desde.setMonth(desde.getMonth() - meses);
  const fmt = (d) => d.toLocaleDateString("sv-SE");
  return { desde: fmt(desde), hasta: fmt(hasta) };
}

export default function HolidaysWorkedCard({ meses = 3 }) {
  const [filas, setFilas] = useState(null);
  const [error, setError] = useState("");
  const [verDetalle, setVerDetalle] = useState(false);

  useEffect(() => {
    let vigente = true;
    const { desde, hasta } = rango(meses);
    fetchHolidaysWorked(desde, hasta)
      .then((datos) => {
        if (vigente) setFilas(datos ?? []);
      })
      .catch((problema) => {
        if (vigente) setError(problema.message);
      });
    return () => {
      vigente = false;
    };
  }, [meses]);

  if (error) return null;

  const total = filas?.length ?? 0;

  return (
    <section
      aria-label="Feriados trabajados"
      className="rounded-xl border border-slate-200/80 bg-white p-4 shadow-sm"
      data-testid="feriados-trabajados"
    >
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 className="text-sm font-bold tracking-tight text-slate-900">
            Feriados trabajados
          </h2>
          <p className="mt-0.5 text-[0.5625rem] leading-relaxed text-slate-500">
            Últimos {meses} meses. El artículo 166 de la Ley 20.744 manda pagar
            esos días con el 100 % de recargo.
          </p>
        </div>
        {!filas && <span className="h-6 w-10 animate-pulse rounded bg-slate-100" />}
        {filas && (
          <span
            className={`text-2xl font-extrabold leading-none ${
              total ? "text-amber-600" : "text-slate-400"
            }`}
          >
            {total}
          </span>
        )}
      </div>

      {filas && total > 0 && (
        <div className="mt-3 border-t border-slate-100 pt-2">
          <button
            aria-expanded={verDetalle}
            className="text-[0.5625rem] font-semibold text-blue-700 hover:underline"
            onClick={() => setVerDetalle(!verDetalle)}
            type="button"
          >
            {verDetalle ? "Ocultar el detalle" : "Ver el detalle"}
          </button>
          {verDetalle && (
            <div className="mt-2 max-h-64 overflow-y-auto rounded-lg border border-slate-100">
              <table className="hr-data-table w-full">
                <thead className="sticky top-0">
                  <tr>
                    <th>Empleado</th>
                    <th>Fecha</th>
                    <th>Feriado</th>
                    <th className="text-center">Entrada</th>
                    <th className="text-center">Salida</th>
                  </tr>
                </thead>
                <tbody>
                  {filas.map((fila) => (
                    <tr key={`${fila.employee_id}-${fila.work_date}`}>
                      <td>{fila.employee_name}</td>
                      <td>{toDisplayDate(fila.work_date)}</td>
                      <td className="text-slate-500">{fila.holiday_name}</td>
                      <td className="text-center">{toTime(fila.clock_in_at)}</td>
                      <td className="text-center">
                        {fila.clock_out_at ? toTime(fila.clock_out_at) : "—"}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      )}

      {filas && total === 0 && (
        <p className="mt-3 border-t border-slate-100 pt-3 text-[0.5625rem] text-slate-500">
          Nadie trabajó en un feriado en ese período.
        </p>
      )}
    </section>
  );
}
