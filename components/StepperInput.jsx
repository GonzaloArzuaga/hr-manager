import React from "react";
import { ChevronLeftIcon, ChevronRightIcon } from "./icons";

// Campo numérico entero con flechas propias del mismo tamaño: las del navegador
// salen desparejas en un campo tan bajo. Las flechas suman o restan 1 sin salir
// de `min` (1 por defecto) y `max`, y avisan el valor nuevo con onStep(name, valor).
// Con `error`, el campo se marca en rojo y el mensaje queda debajo.
// `className` son las clases del input, sin margen; el margen va en `wrapperClassName`.
export default function StepperInput({
  className,
  error = "",
  id,
  label,
  max,
  min = 1,
  name,
  onChange,
  onInvalid,
  onStep,
  placeholder,
  prefix,
  required = false,
  value,
  wrapperClassName = "mt-1 block",
}) {
  const buttonClassName =
    "flex flex-1 items-center justify-center text-slate-500 hover:bg-slate-100 hover:text-slate-800 focus:outline-none focus-visible:bg-blue-50 focus-visible:text-blue-700 disabled:cursor-not-allowed disabled:opacity-40";
  const invalidClassName = "!border-red-400 !bg-red-50/60 !ring-1 !ring-red-400 focus:!border-red-500 focus:!ring-red-500";
  const current = value === "" || value === null || !Number.isFinite(Number(value)) ? null : Math.round(Number(value));

  function step(delta) {
    const next = current === null ? min : current + delta;
    onStep(name, Math.max(min, max === undefined ? next : Math.min(max, next)));
  }

  return (
    <span className={wrapperClassName}>
      <span className="relative block">
        {prefix && (
          <span aria-hidden="true" className="pointer-events-none absolute inset-y-0 left-2.5 flex items-center text-[0.5625rem] text-slate-500">
            {prefix}
          </span>
        )}
        <input
          aria-describedby={error ? `${id}-error` : undefined}
          aria-invalid={error ? true : undefined}
          className={`${className} ${error ? invalidClassName : ""} ${prefix ? "!pl-5" : ""} !pr-6 [appearance:textfield] [&::-webkit-inner-spin-button]:appearance-none [&::-webkit-outer-spin-button]:appearance-none`}
          id={id}
          max={max}
          min={min}
          name={name}
          onChange={onChange}
          onInvalid={onInvalid}
          placeholder={placeholder}
          required={required}
          step="1"
          type="number"
          value={value ?? ""}
        />
        <span className="absolute inset-y-px right-px flex w-5 flex-col overflow-hidden rounded-r-lg border-l border-slate-200">
          <button
            aria-label={`Aumentar ${label} en 1`}
            className={buttonClassName}
            disabled={max !== undefined && current !== null && current >= max}
            onClick={() => step(1)}
            type="button"
          >
            <ChevronLeftIcon className="h-2.5 w-2.5 rotate-90" />
          </button>
          <button
            aria-label={`Disminuir ${label} en 1`}
            className={`${buttonClassName} border-t border-slate-200`}
            disabled={current !== null && current <= min}
            onClick={() => step(-1)}
            type="button"
          >
            <ChevronRightIcon className="h-2.5 w-2.5 rotate-90" />
          </button>
        </span>
      </span>
      {error && (
        <span className="mt-1 block text-[0.5625rem] font-medium text-red-600" id={`${id}-error`} role="alert">
          {error}
        </span>
      )}
    </span>
  );
}

// Mensaje en rojo para el campo cuando el navegador lo marca inválido (min, max, vacío, decimales)
export function stepperValidityMessage(input) {
  const { validity } = input;
  if (validity.valueMissing || validity.badInput) return "Completá este campo con un número.";
  if (validity.rangeUnderflow) return `El mínimo aceptado es de ${input.min}.`;
  if (validity.rangeOverflow) return `El máximo aceptado es de ${input.max}.`;
  if (validity.stepMismatch) return "Tiene que ser un número entero.";
  return input.validationMessage;
}
