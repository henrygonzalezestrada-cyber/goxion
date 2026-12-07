    (() => {
            const GXCORE = window.GOXION_CORE;
const LOGIN_URL = GXCORE.endpoint("login-goxion");
        const MI_URL = GXCORE.endpoint("mi-espacio");
        const NOTIFY_URL = GXCORE.endpoint("notificar-goxion");
        const INVENTARIO_PUBLICO_URL = GXCORE.endpoint("inventario-publico");
        const CANCELACIONES_CLIENTE_URL = GXCORE.endpoint("cancelaciones-cliente");
        const CREDENCIALES_CLIENTE_URL = GXCORE.endpoint("credenciales-cliente");
        const NOVEDADES_CLIENTE_URL = GXCORE.endpoint("novedades-cliente");
        const ESTADO_CUENTA_URL = GXCORE.endpoint("estado-cuenta-beta");
        const ACCESOS_CLIENTE_URL = GXCORE.endpoint("accesos-cliente-beta");
        const TOKEN_KEY = GXCORE.STORAGE.CLIENT_TOKEN;

        async function missionRequest(payload) {
            const token = localStorage.getItem(TOKEN_KEY) || "";
            if(!token) throw new Error("Sesión requerida");
            const r = await fetch(MI_URL, {
                method:"POST",
                headers:{"Content-Type":"application/json","X-Client-Token":token},
                body:JSON.stringify(payload)
            });
            const {text,json} = await parseJSON(r);
            if(!r.ok || json?.ok !== true) throw new Error(json?.error || text || "No fue posible sincronizar el avance.");
            return json;
        }

        window.goxionMissionAPI = {
            completeIndex: (index) => missionRequest({modo:"completar_mision",mision_index:Number(index)}),
            completeType: (tipo, version) => missionRequest({modo:"completar_mision_tipo",tipo:String(tipo||"").toUpperCase(),...(version!=null?{misiones_version:Number(version)}:{})}),
            importLegacy: (indices, version) => missionRequest({modo:"importar_progreso_misiones",indices,misiones_version:Number(version||1)})
        };

        async function migrarProgresoLocalSiExiste(data) {
            const c = data?.cliente, g = data?.gamificacion;
            if(!c?.folio || !g) return data;
            const key = `goxion_missions_${c.folio}`;
            const versionKey = `goxion_missions_version_${c.folio}`;
            const recentKey = `goxion_recent_mission_${c.folio}`;
            const payKey = `goxion_mission_pago_completed_${c.folio}`;
            let indices = [];
            try { indices = JSON.parse(localStorage.getItem(key) || "[]"); } catch {}
            const version = Number(localStorage.getItem(versionKey) || g.misiones_version || 1);

            if(Array.isArray(indices) && indices.length) {
                try {
                    const migrated = await window.goxionMissionAPI.importLegacy(indices, version);
                    data.misiones_progreso = Array.isArray(migrated?.progreso) ? migrated.progreso : data.misiones_progreso;
                } catch(e) {
                    console.warn("No se pudo migrar progreso local anterior:", e);
                    return data;
                }
            }
            localStorage.removeItem(key);
            localStorage.removeItem(versionKey);
            localStorage.removeItem(recentKey);
            localStorage.removeItem(payKey);
            return data;
        }



        async function cargarExtrasPrivados(data, token) {
            if(!data || !token) return data;

            const request = async (url, accion="listar") => {
                const reader=window.GOXION_FEED_READS;
                const r=reader?await reader.request(url,{accion,datos:{}},token):await fetch(url,{
                    method:"POST",
                    headers:{"Content-Type":"application/json","X-Client-Token":token},
                    body:JSON.stringify({accion,datos:{}}),
                    cache:"no-store"
                });
                const {text,json}=await parseJSON(r);
                if(!r.ok || json?.ok!==true) throw new Error(json?.error || text || "No disponible");
                return json;
            };

            const emptyServices=!!window.GOXION_FEED_READS&&Array.isArray(data.servicios)&&data.servicios.length===0;
            const [cancelaciones,credenciales,novedades,estadoCuenta,accesosCliente,estadoFinanciero]=await Promise.allSettled([
                request(CANCELACIONES_CLIENTE_URL),
                emptyServices?Promise.resolve({}):request(CREDENCIALES_CLIENTE_URL),
                emptyServices?Promise.resolve({}):request(NOVEDADES_CLIENTE_URL),
                request(ESTADO_CUENTA_URL,"mi_estado"),
                emptyServices?Promise.resolve({}):request(ACCESOS_CLIENTE_URL),
                window.GOXION_FINANCIAL?.clientState?.() ?? Promise.resolve(null)
            ]);

            if(cancelaciones.status==="fulfilled") {
                data.cancelaciones=Array.isArray(cancelaciones.value?.solicitudes)
                    ? cancelaciones.value.solicitudes
                    : [];
            } else {
                console.warn("Cancelaciones Mi Espacio:",cancelaciones.reason);
                data.cancelaciones=[];
            }

            if(credenciales.status==="fulfilled") {
                data.credenciales_entregas=Array.isArray(credenciales.value?.entregas)
                    ? credenciales.value.entregas
                    : [];
            } else {
                console.warn("Credenciales Mi Espacio:",credenciales.reason);
                data.credenciales_entregas=[];
            }

            if(novedades.status==="fulfilled") {
                data.novedades_servicio=Array.isArray(novedades.value?.novedades)
                    ? novedades.value.novedades
                    : [];
            } else {
                console.warn("Novedades Mi Espacio:",novedades.reason);
                data.novedades_servicio=[];
            }

            const legacyEstadoCuenta = estadoCuenta.status==="fulfilled"
                ? (estadoCuenta.value?.estado_cuenta || null)
                : null;
            const financialEstadoCuenta = estadoFinanciero.status==="fulfilled"
                ? (estadoFinanciero.value || null)
                : null;
            const financeSelection = window.GOXION_FINANCIAL?.selectCompatibleState
                ? window.GOXION_FINANCIAL.selectCompatibleState(
                    legacyEstadoCuenta,
                    financialEstadoCuenta,
                    data?.cliente?.id || "",
                    true // Sin fallback al saldo global heredado
                  )
                : { state: {
                    ok:false, estado:"revision", total_actual:null,
                    total_label:"Importe por conciliar",requiere_revision:true,
                    cobrable:false,publicable:false,permitir_pago_global:false
                  }, audit: {
                    source: "hybrid-blocked",
                    financial_valid:false,
                    compared:false,
                    matches:null,
                    differences:[]
                  } };

            data.estado_cuenta = financeSelection.state;
            window.__GOXION_AYUDA_FINANCE_AUDIT = Object.freeze({
                ...financeSelection.audit,
                checked_at:new Date().toISOString()
            });

            if (financeSelection.audit.compared && financeSelection.audit.matches === false) {
                console.warn("GOXION Ayuda · diferencia financiera detectada", financeSelection.audit.differences);
            }
            if(!legacyEstadoCuenta && estadoCuenta.status!=="fulfilled") {
                console.warn("Estado de cuenta central Mi Espacio:",estadoCuenta.reason || "No disponible");
            }

            if(accesosCliente.status==="fulfilled") {
                data.cliente_accesos=Array.isArray(accesosCliente.value?.accesos)
                    ? accesosCliente.value.accesos
                    : [];
            } else {
                console.warn("Accesos reales Mi Espacio:",accesosCliente.reason || "No disponible");
                data.cliente_accesos=[];
            }

            return data;
        }

function goxionViewModelAdapter(data) {
    const viewModel = {
        _goxion_config: {
            alertas: data?.alertas || {},
            serviciosGlobales: Array.isArray(data?.catalogo) ? data.catalogo : [],
            combo_upsell: data?.configuracion?.combo_upsell !== false
        }
    };

    if (data?.cliente) {
        const c = data.cliente;
        const key = c.clave || "";
        viewModel[key] = {
            id: c.id,
            clave: c.clave,
            folio: c.folio || "",
            nombre: c.nombre || "",
            usuario_acceso: c.usuario_acceso || "",
            dia_pago: Number(c.dia_pago || 15),
            estado: c.estado || "pendiente",
            pago_en_revision: c.pago_en_revision === true,
            pago_revision_estado: c.pago_revision_estado || "",
            pago_revision_mensaje: c.pago_revision_mensaje || "",
            pago_revision_monto_faltante: Number(c.pago_revision_monto_faltante || 0),
            pago_revision_updated_at: c.pago_revision_updated_at || null,
            pagos_puntuales: Number(c.pagos_puntuales || 0),
            descuento_fallas: Number(c.descuento_fallas || 0),
            origen_cliente: c.origen_cliente || "",
            promo_nuevo_elegible: c.promo_nuevo_elegible === true,
            created_at: c.created_at || null,
            estado_cuenta: data?.estado_cuenta || null,
            servicios: (data.servicios || []).map(s => {
                const serviceCancellations=(data.cancelaciones || [])
                    .filter(x => String(x.cliente_servicio_id || "") === String(s.id || ""))
                    .sort((a,b) => new Date(b.created_at || b.solicitada_at || 0) - new Date(a.created_at || a.solicitada_at || 0));
                const openCancellation=serviceCancellations.find(x => ["solicitada","aprobada"].includes(String(x.estado || "").toLowerCase()));
                const latestCancellation=openCancellation || serviceCancellations[0] || null;

                const pendingCredential=(data.credenciales_entregas || []).find(x =>
                    String(x.cliente_servicio_id || "") === String(s.id || "") &&
                    String(x.estado || "").toLowerCase() === "pendiente" &&
                    x.activa !== false &&
                    x.servicio_activo !== false
                ) || null;

                return {
                    id: s.id,
                    nombre: s.nombre,
                    promocion: s.promocion || null,
                    monto: Number(s.monto || 0),
                    correo_login: s.correo_login || "",
                    perfil_nombre: s.perfil_nombre || "",
                    perfil_pin: s.perfil_pin || "",
                    accesos: (data.cliente_accesos || [])
                        .filter(a => String(a.cliente_servicio_id || "") === String(s.id || ""))
                        .sort((a,b) =>
                            String(a.servicio || "").localeCompare(String(b.servicio || ""),"es") ||
                            Number(a.ordinal || 1)-Number(b.ordinal || 1)
                        )
                        .map(a => ({
                            id: a.id || "",
                            servicio_id: a.servicio_id || "",
                            servicio: a.servicio || s.nombre || "Servicio",
                            modo_acceso: a.modo_acceso || "compartido",
                            ordinal: Number(a.ordinal || 1),
                            correo: a.correo || "",
                            perfil_nombre: a.perfil_nombre || "",
                            perfil_pin: a.perfil_pin || "",
                            estado_invitacion: a.estado_invitacion || "",
                            configurado: a.configurado === true
                        })),
                    cancelacion: latestCancellation,
                    credencial_pendiente: pendingCredential,
                    novedades: (data.novedades_servicio || []).filter(n =>
                        String(n.cliente_servicio_id || "") === String(s.id || "")
                    )
                };
            }),
            historial_pagos: (data.pagos || []).map(p => ({
                id: p.id,
                fecha: p.periodo || p.fecha || "",
                fecha_pago: p.fecha || "",
                monto: Number(p.monto || 0),
                estado: p.estado || "pagado",
                notas: p.notas || "",
                puntual: typeof p.puntual === "boolean" ? p.puntual : null,
                lealtad_efecto: p.lealtad_efecto || "",
                racha_resultado: p.racha_resultado == null ? null : Number(p.racha_resultado)
            })),
            gamificacion: data.gamificacion ? {...data.gamificacion, progreso: Array.isArray(data.misiones_progreso) ? data.misiones_progreso : []} : null,
            referido_activo: Array.isArray(data.referidos) && data.referidos.length ? data.referidos[0] : undefined,
            descuentos_especiales: (data.descuentos || []).map(d => ({
                id: d.id,
                concepto: d.descripcion || "Descuento",
                monto: Number(d.monto || 0)
            }))
        };
    }

    return viewModel;
}


        async function parseJSON(r) {
            const t = await r.text();
            let j = {};
            try { j = t ? JSON.parse(t) : {}; } catch {}
            return { text:t, json:j };
        }

        async function aplicarInventarioPublico(viewModel) {
            try {
                const r = await fetch(INVENTARIO_PUBLICO_URL, {
                    method: "POST",
                    headers: { "Content-Type": "application/json" },
                    body: "{}"
                });

                const { text, json } = await parseJSON(r);
                if (!r.ok || json?.ok !== true) {
                    throw new Error(json?.error || text || "Inventario no disponible");
                }

                const porId = new Map((json.inventario || []).map(x => [String(x.id), x]));
                const porNombre = new Map((json.inventario || []).map(x => [String(x.nombre).toLowerCase(), x]));

                const catalogo = viewModel?._goxion_config?.serviciosGlobales;
                if (Array.isArray(catalogo)) {
                    catalogo.forEach(s => {
                        const info =
                            porId.get(String(s.id || s._id || "")) ||
                            porNombre.get(String(s.nombre || "").toLowerCase());

                        if (info) {
                            s.disponibles_servidor = Number(info.disponibles || 0);
                            s.modo_inventario = info.modo || "automatico";
                        }
                    });
                }

                return viewModel;
            } catch (e) {
                console.error("Inventario público:", e);
                return viewModel;
            }
        }

        window.goxionReloadPrivateClientView = async function() {
            const token = localStorage.getItem(TOKEN_KEY) || "";
            if (!token) return null;

            const reader=window.GOXION_FEED_READS;
            const r = reader?await reader.request(MI_URL,{},token):await fetch(MI_URL, {
                method:"POST",
                headers:{"Content-Type":"application/json","X-Client-Token":token},
                body:JSON.stringify({}),
                cache:"no-store"
            });
            const {text,json} = await parseJSON(r);

            if (!r.ok || json?.ok !== true) {
                const error = new Error(json?.error || text || "No fue posible actualizar Mi Espacio.");
                error.status = r.status;
                throw error;
            }

            if(reader&&localStorage.getItem(TOKEN_KEY)!==token)return null;
            if(!reader)window.goxionCurrentClientKey = String(json?.cliente?.clave || getCurrentClientKey() || "");
            await cargarExtrasPrivados(json,token);
            if(reader&&localStorage.getItem(TOKEN_KEY)!==token)return null;
            if(reader)window.goxionCurrentClientKey = String(json?.cliente?.clave || getCurrentClientKey() || "");

            const viewModel = goxionViewModelAdapter(json);
            const key = String(window.goxionCurrentClientKey || json?.cliente?.clave || "");

            return {
                key,
                viewModel,
                cliente: key ? viewModel?.[key] || null : null
            };
        };

        async function cargarPublicoOCliente() {
            const token = localStorage.getItem(TOKEN_KEY) || "";

            if (token) {
                try {
                    const r = await fetch(MI_URL, {
                        method:"POST",
                        headers:{"Content-Type":"application/json","X-Client-Token":token},
                        body:JSON.stringify({})
                    });
                    const {json} = await parseJSON(r);
                    if (r.ok && json?.ok === true) {
                        window.goxionCurrentClientKey = String(json?.cliente?.clave || "");
                        await migrarProgresoLocalSiExiste(json);
                        await cargarExtrasPrivados(json,token);
                        return await aplicarInventarioPublico(goxionViewModelAdapter(json));
                    }
                    if (r.status === 401) {
                        localStorage.removeItem(TOKEN_KEY);
                        window.goxionCurrentClientKey = "";
                    }
                } catch (e) {
                    console.error("Mi Espacio:", e);
                }
            }

            window.goxionCurrentClientKey = "";
            const r = await fetch(MI_URL, {
                method:"POST",
                headers:{"Content-Type":"application/json"},
                body:JSON.stringify({modo:"publico"})
            });
            const {text,json} = await parseJSON(r);
            if (!r.ok || json?.ok !== true) throw new Error(json?.error || text || "No fue posible cargar el catálogo.");
            return await aplicarInventarioPublico(goxionViewModelAdapter(json));
        }

        cargarDatosYVerificarSesion = async function() {
            try {
                globalClientesData = await cargarPublicoOCliente();
                cargarCatalogo(globalClientesData);
                renderizarSoporteDinamico(globalClientesData);

                const savedKey = getCurrentClientKey();
                if (savedKey && globalClientesData[savedKey]) {
                    // Sesión válida: reconstruimos y reactivamos Mi Espacio.
                    renderDashboard(savedKey);
                    switchTab("inicio");
                    // Anuncio solo tras recuperar y validar el cliente real.
                    window.dispatchEvent(new Event("goxion:client-ready"));
                } else {
                    // Token inexistente/expirado: volvemos limpiamente a la vista pública.
                    const headerText = document.getElementById("header-btn-text");
                    const tabIcon = document.getElementById("tab-inicio-icon");
                    const tabText = document.getElementById("tab-inicio-text");
                    const guestCard = document.getElementById("guest-action-card");

                    if (headerText) headerText.innerText = "Mi Espacio";
                    if (tabIcon) tabIcon.innerText = "🏠";
                    if (tabText) tabText.innerText = "Inicio";
                    if (guestCard) guestCard.style.display = "block";

                    switchTab("inicio");
                }
            } catch (e) {
                console.error("Error cargando GOXION", e);
                const dynamicAlert = document.getElementById("dynamic-alert");
                const alertContent = document.getElementById("alert-content");
                if (dynamicAlert && alertContent) {
                    alertContent.innerHTML = "<strong>No fue posible sincronizar con GOXION.</strong><br>Intenta recargar la página.";
                    if(document.documentElement.hasAttribute("data-gx-smart-hero")){
                        dynamicAlert.dataset.gxSyncError="true";
                        dynamicAlert.hidden=false;
                    }
                    dynamicAlert.style.display = "flex";
                }
            }
        };

        iniciarSesion = async function() {
            const inputId = document.getElementById("login-id").value.trim();
            const inputPin = document.getElementById("login-pin").value.trim();
            const errorMsg = document.getElementById("login-error");
            const loginBtn = document.getElementById("btn-login-submit");

            const setLoginState = (state, text) => {
                if (!loginBtn) return;
                loginBtn.classList.remove("gx-validating", "gx-success", "gx-error");
                if (state) loginBtn.classList.add(state);
                loginBtn.innerHTML = text;
            };

            if (!inputId || !inputPin) {
                setLoginState("gx-error", "✕ Datos incompletos");
                errorMsg.innerText = "Por favor ingresa tu Nombre y PIN de acceso.";
                errorMsg.style.display = "block";
                setTimeout(() => setLoginState("", "Validar acceso"), 1050);
                return;
            }

            setLoginState("gx-validating", "Validando información…");
            loginBtn.disabled = true;
            errorMsg.style.display = "none";

            try {
                const lr = await fetch(LOGIN_URL, {
                    method:"POST",
                    headers:{"Content-Type":"application/json"},
                    body:JSON.stringify({nombre:inputId, pin:inputPin})
                });
                const {text:lt,json:login} = await parseJSON(lr);

                if (!lr.ok || login?.ok !== true || !login?.session_token) {
                    throw new Error(login?.error || lt || "Datos incorrectos.");
                }

                localStorage.setItem(TOKEN_KEY, login.session_token);
                window.goxionCurrentClientKey = login.cliente.clave;
                actualizarBloqueoSoporte();

                const dr = await fetch(MI_URL, {
                    method:"POST",
                    headers:{"Content-Type":"application/json","X-Client-Token":login.session_token},
                    body:"{}"
                });
                const {text:dt,json:data} = await parseJSON(dr);
                if (!dr.ok || data?.ok !== true) throw new Error(data?.error || dt || "No fue posible abrir Mi Espacio.");

                window.goxionCurrentClientKey = String(login.cliente.clave || data?.cliente?.clave || "");
                await migrarProgresoLocalSiExiste(data);
                await cargarExtrasPrivados(data,login.session_token);
                globalClientesData = await aplicarInventarioPublico(goxionViewModelAdapter(data));
                cargarCatalogo(globalClientesData);
                renderizarSoporteDinamico(globalClientesData);

                errorMsg.style.display = "none";
                setLoginState("gx-success", "✓ Validación exitosa");

                const guestCard = document.getElementById("guest-action-card");
                if (guestCard) guestCard.style.display = "none";

                renderDashboard(login.cliente.clave);
                notificarAdmin("logins", "🟢 Nuevo Inicio de Sesión", `El cliente **${login.cliente.nombre}** acaba de entrar a su app.`, "2ea043");

                setTimeout(() => {
                    closeAuthSheet();
                    switchTab("inicio");
                    window.dispatchEvent(new Event("goxion:client-ready"));
                    loginBtn.disabled = false;
                    setTimeout(() => setLoginState("", "Validar acceso"), 220);
                }, 470);

            } catch (e) {
                console.error(e);
                setLoginState("gx-error", "✕ Datos incorrectos");
                errorMsg.innerText = e?.message || "Datos incorrectos. Verifica tu Nombre y Código.";
                errorMsg.style.display = "block";
                loginBtn.disabled = false;

                setTimeout(() => {
                    setLoginState("", "Validar acceso");
                }, 1300);
            }
        };

        cerrarSesion = function() {
            window.dispatchEvent(new Event("goxion:client-logout"));
            localStorage.removeItem(TOKEN_KEY);
            window.goxionCurrentClientKey = "";
            actualizarBloqueoSoporte();
            resetSesionVisual();
        };

        notificarAdmin = async function(categoria, titulo, mensaje, colorHex = "00f2fe", referencia = "") {
            const headers = {"Content-Type":"application/json"};
            const token = localStorage.getItem(TOKEN_KEY) || "";

            if (categoria !== "pedidos" && token) {
                headers["X-Client-Token"] = token;
            }

            const response = await fetch(NOTIFY_URL, {
                method:"POST",
                headers,
                body:JSON.stringify({
                    categoria,
                    titulo,
                    mensaje,
                    colorHex,
                    session_token: token,
                    referencia
                })
            });
            const data = await response.json().catch(() => ({}));
            if(!response.ok || data?.ok !== true) throw new Error(data?.error || "No se pudo registrar la notificación.");
            return data;
        };

    })();
    
