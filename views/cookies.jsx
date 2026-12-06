import React from "react";
import LegalPage from "../components/LegalPage";

const sections = [
  {
    title: "Qué guardamos en tu navegador",
    paragraphs: [
      "HRManager no usa cookies. Guarda en tu navegador solo dos cosas: la sesión de usuario, en el almacenamiento de la pestaña (sessionStorage), cuando iniciás sesión; y el aviso de que ya pediste una demostración, en el almacenamiento local (localStorage), cuando enviás el formulario de Precios.",
    ],
    items: [
      "Sesión de usuario: contiene el token de acceso y el de renovación que emite el servicio de autenticación. Permite mantener la sesión iniciada mientras navegás por los paneles y renovarla automáticamente.",
      "Identificador de pestaña: un código aleatorio que distingue la sesión de cada pestaña. No contiene datos personales.",
      "Solicitud de demostración: el email que ingresaste y la fecha del envío. Sirve para seguir mostrándote la confirmación aunque recargues o vuelvas a la página, en lugar del formulario.",
    ],
  },
  {
    title: "Por qué es necesario",
    paragraphs: [
      "Sin la sesión no es posible iniciar sesión ni usar los paneles, y el aviso de demostración evita enviar la misma solicitud dos veces. Por ser estrictamente necesarios para prestar el servicio, no requieren un consentimiento aparte. No se usa con fines publicitarios, de analítica ni de seguimiento.",
    ],
  },
  {
    title: "Cuánto dura y cómo borrarlo",
    paragraphs: [
      "La sesión se elimina al cerrar sesión, al salir de las pantallas del panel o al cerrar la pestaña o el navegador. Cada pestaña tiene su propia sesión, por lo que al abrir el sistema en una pestaña nueva hay que volver a iniciar sesión.",
      "El aviso de demostración se borra solo a las 24 horas, o antes si borrás los datos de navegación del sitio.",
    ],
  },
  {
    title: "Cambios en esta política",
    paragraphs: [
      "Si en el futuro incorporamos cookies u otro almacenamiento, actualizaremos esta página y, cuando corresponda, te pediremos el consentimiento. Para más información sobre el tratamiento de tus datos, consultá la Política de privacidad.",
    ],
  },
];

export default function Cookies() {
  return (
    <LegalPage
      intro="Esta política explica qué información guarda HRManager en tu navegador y para qué."
      sections={sections}
      title="Política de cookies"
      updatedAt="2 de diciembre de 2026"
    />
  );
}
