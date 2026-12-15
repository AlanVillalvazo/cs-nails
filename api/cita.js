// Devuelve un archivo de calendario (.ics) para que el iPhone agregue la cita con recordatorios.
// /api/cita?s=20261215T080000&e=20261215T100000&t=Titulo&d=Detalle&l=Lugar
const limpio = (v, n) => String(v || "").replace(/[\r\n]+/g, " ").replace(/[,;\\]/g, " ").slice(0, n);
const fecha = v => (/^\d{8}T\d{6}$/.test(v || "") ? v : null);
module.exports = (req, res) => {
  const q = req.query || {};
  const s = fecha(q.s), e = fecha(q.e);
  if (!s || !e) { res.status(400).send("Fecha no válida"); return; }
  const now = new Date().toISOString().replace(/[-:]/g, "").slice(0, 15) + "Z";
  const ics = [
    "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//CS Nails//Citas//ES", "CALSCALE:GREGORIAN", "METHOD:PUBLISH",
    "BEGIN:VEVENT",
    `UID:${s}-${Math.random().toString(36).slice(2)}@cs-nails.vercel.app`,
    `DTSTAMP:${now}`,
    `DTSTART;TZID=America/Monterrey:${s}`,
    `DTEND;TZID=America/Monterrey:${e}`,
    `SUMMARY:${limpio(q.t, 80) || "Cita CS Nails"}`,
    `DESCRIPTION:${limpio(q.d, 300)}`,
    `LOCATION:${limpio(q.l, 300)}`,
    "BEGIN:VALARM", "TRIGGER:-P1D", "ACTION:DISPLAY", "DESCRIPTION:Mañana es tu cita en CS Nails", "END:VALARM",
    "BEGIN:VALARM", "TRIGGER:-PT2H", "ACTION:DISPLAY", "DESCRIPTION:Tu cita en CS Nails es en 2 horas", "END:VALARM",
    "END:VEVENT", "END:VCALENDAR"
  ].join("\r\n");
  res.setHeader("Content-Type", "text/calendar; charset=utf-8");
  res.setHeader("Content-Disposition", 'inline; filename="cita-cs-nails.ics"');
  res.setHeader("Cache-Control", "no-store");
  res.status(200).send(ics);
};
