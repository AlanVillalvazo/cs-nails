// Manda un aviso al teléfono de Cristina cuando llega o se cancela una cita, o alguien se anota en lista de espera.
// La llama la base de datos (trigger _avisar), que le pasa las llaves y los teléfonos registrados.
import webpush from "npm:web-push@3.6.7";

const DN = ["Lunes", "Martes", "Miércoles", "Jueves", "Viernes", "Sábado", "Domingo"];
const MO = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"];
const hora = (t: string) => { let [h, m] = t.split(":").map(Number); const ap = h >= 12 ? "P.M." : "A.M."; h = h % 12 || 12; return `${h}:${String(m).padStart(2, "0")} ${ap}`; };
const dia = (wk: string, d: number) => { const [y, m, dd] = wk.split("-").map(Number); const x = new Date(Date.UTC(y, m - 1, dd + d)); return `${DN[d]} ${x.getUTCDate()} ${MO[x.getUTCMonth()]}`; };

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("ok");
  let j;
  try { j = await req.json(); } catch { return new Response("no", { status: 400 }); }
  const { tipo, r, vapid, subs } = j ?? {};
  if (!vapid?.pub || !vapid?.priv || !Array.isArray(subs) || !r) return new Response("no", { status: 400 });
  let title = "CS Nails", body = "";
  if (tipo === "nueva") { title = `Nueva cita: ${r.name}`; body = `${dia(r.wk, r.d)} · ${hora(r.t)} · ${r.service}${r.place === "A domicilio" ? " · A domicilio" : ""}`; }
  else if (tipo === "cancelada") { title = `Cita cancelada: ${r.name}`; body = `${dia(r.wk, r.d)} · ${hora(r.t)} quedó libre otra vez`; }
  else if (tipo === "espera") { title = `Lista de espera: ${r.name}`; body = r.pref ? `Prefiere: ${r.pref}` : "Quiere un lugar si se libera uno"; }
  else if (tipo === "recordatorio") { title = `En 2 horas: ${r.name}`; body = `${hora(r.t)} · ${r.service}${r.place === "A domicilio" ? " · A domicilio" : ""} · Toca para mandarle recordatorio`; }
  else if (tipo === "manana") { const l = (r.lista ?? []) as { name: string; t: string }[]; title = l.length === 1 ? "Mañana tienes 1 cita" : `Mañana tienes ${l.length} citas`; body = l.map((x) => `${hora(x.t)} ${x.name}`).join(" · ") + " · Toca para mandar recordatorios"; }
  else if (tipo === "reporte") { const MES = ["enero","febrero","marzo","abril","mayo","junio","julio","agosto","septiembre","octubre","noviembre","diciembre"]; title = `Tu reporte de ${MES[(r.mes ?? 1) - 1]} está listo`; body = `${r.n} cita${r.n === 1 ? "" : "s"} realizada${r.n === 1 ? "" : "s"} · $${Number(r.total).toLocaleString("es-MX")} · Toca para verlo`; }
  else return new Response("ok");
  webpush.setVapidDetails("mailto:avisos@cs-nails.vercel.app", vapid.pub, vapid.priv);
  const payload = JSON.stringify({ title, body, url: tipo === "reporte" ? "/#resumen" : "/#citas", tag: `cs-${tipo}-${r.id ?? Date.now()}`, renotify: true });
  const out = await Promise.allSettled(subs.slice(0, 20).map((s: webpush.PushSubscription) => webpush.sendNotification(s, payload, { TTL: 86400, urgency: "high" })));
  const sent = out.filter((x) => x.status === "fulfilled").length;
  return new Response(JSON.stringify({ sent, total: subs.length }), { headers: { "Content-Type": "application/json" } });
});
