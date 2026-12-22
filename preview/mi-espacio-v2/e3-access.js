/* E3 · Espejo de Ayuda. Adaptación local de 01b, 08 y 12. */
;
        function gxWelcomeReducedMotion() {
            return Boolean(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches);
        }

        function gxWelcomeTrigger() {
            return document.querySelector('.gx-welcome-trigger');
        }

        function gxWelcomeValidRect(rect) {
            return rect && rect.width > 2 && rect.height > 2;
        }

        function gxWelcomeSetShellRect(shell,rect) {
            shell.style.left=`${rect.left}px`;
            shell.style.top=`${rect.top}px`;
            shell.style.width=`${rect.width}px`;
            shell.style.height=`${rect.height}px`;
        }

        function gxWelcomeShellKeyframe(rect,radius) {
            return {
                left:`${rect.left}px`,
                top:`${rect.top}px`,
                width:`${rect.width}px`,
                height:`${rect.height}px`,
                borderRadius:radius
            };
        }

        function gxWelcomeContentNodes(sheet) {
            if(!sheet) return [];
            return [...sheet.children].filter(el =>
                !el.classList.contains('gx-welcome-close')
                && !el.hidden
            );
        }

        async function gxWelcomeRevealContent(modal,sheet,cycle) {
            if(!modal || !sheet || cycle !== gxWelcomeCycle) return;

            const nodes=gxWelcomeContentNodes(sheet);

            if(
                gxWelcomeReducedMotion()
                || typeof sheet.animate!=='function'
            ) {
                modal.classList.remove('gx-welcome-content-entering');
                return;
            }

            modal.classList.add('gx-welcome-content-entering');

            const sheetAnim=sheet.animate([
                {opacity:0,transform:'translateY(6px) scale(.995)'},
                {opacity:1,transform:'translateY(0) scale(1)'}
            ],{
                duration:320,
                easing:'cubic-bezier(.2,.82,.2,1)',
                fill:'both'
            });

            const childAnimations=nodes.map((node,index)=>node.animate([
                {opacity:0,transform:'translateY(9px)',filter:'blur(2.5px)'},
                {opacity:1,transform:'translateY(0)',filter:'blur(0)'}
            ],{
                duration:360,
                delay:70 + index*42,
                easing:'cubic-bezier(.2,.8,.2,1)',
                fill:'both'
            }));

            try {
                await Promise.all([
                    sheetAnim.finished,
                    ...childAnimations.map(a=>a.finished)
                ]);
            } catch(_) {}

            if(cycle !== gxWelcomeCycle) return;

            modal.classList.remove('gx-welcome-content-entering');
            sheetAnim.cancel();
            childAnimations.forEach(a=>a.cancel());
        }

        async function gxWelcomeHideContent(sheet) {
            if(
                !sheet
                || gxWelcomeReducedMotion()
                || typeof sheet.animate!=='function'
            ) return;

            const nodes=gxWelcomeContentNodes(sheet);
            const animations=nodes.map((node,index)=>node.animate([
                {opacity:1,transform:'translateY(0)',filter:'blur(0)'},
                {opacity:0,transform:'translateY(-5px)',filter:'blur(1.5px)'}
            ],{
                duration:170,
                delay:index*12,
                easing:'cubic-bezier(.4,0,.7,.2)',
                fill:'forwards'
            }));

            try {
                await Promise.all(animations.map(a=>a.finished));
            } catch(_) {}
        }

        async function gxAnimateWelcomeOpen(fromRect,cycle) {
            const modal=document.getElementById('gx-welcome-modal');
            const sheet=modal?.querySelector('.gx-welcome-sheet');
            const shell=document.getElementById('gx-welcome-morph-shell');
            if(!modal || !sheet) return;

            const targetRect=sheet.getBoundingClientRect();

            if(
                !shell ||
                !gxWelcomeValidRect(fromRect) ||
                !gxWelcomeValidRect(targetRect) ||
                gxWelcomeReducedMotion() ||
                typeof shell.animate!=='function'
            ) {
                modal.classList.remove('gx-welcome-preparing','gx-welcome-morphing');
                modal.classList.add('gx-welcome-ready');
                return;
            }

            gxWelcomeSetShellRect(shell,fromRect);
            shell.hidden=false;
            modal.classList.add('gx-welcome-morphing');

            try {
                await shell.animate([
                    {...gxWelcomeShellKeyframe(fromRect,'20px'),opacity:1,filter:'saturate(1) brightness(1)'},
                    {
                        ...gxWelcomeShellKeyframe({
                            left:targetRect.left,
                            top:targetRect.top + targetRect.height*.015,
                            width:targetRect.width,
                            height:targetRect.height*.97
                        },'24px'),
                        offset:.78,
                        opacity:1,
                        filter:'saturate(1.06) brightness(1.02)'
                    },
                    {...gxWelcomeShellKeyframe(targetRect,'24px'),opacity:1,filter:'none'}
                ],{
                    duration:560,
                    easing:'cubic-bezier(.2,.82,.18,1)',
                    fill:'forwards'
                }).finished;
            } catch(_) {}

            if(cycle !== gxWelcomeCycle) return;

            /* La tarjeta entra antes de que desaparezca el shell:
               evita el “pum” del contenido apareciendo de golpe. */
            modal.classList.add('gx-welcome-content-entering');
            modal.classList.remove('gx-welcome-preparing','gx-welcome-morphing');
            modal.classList.add('gx-welcome-ready');

            const shellFade = shell.animate(
                [{opacity:1},{opacity:.54,offset:.48},{opacity:0}],
                {duration:300,easing:'ease-out',fill:'forwards'}
            );

            await gxWelcomeRevealContent(modal,sheet,cycle);

            try { await shellFade.finished; } catch(_) {}

            if(cycle !== gxWelcomeCycle) return;
            shell.hidden=true;
            shell.getAnimations().forEach(a=>a.cancel());
        }

        function solicitarCuenta(event) {
            event?.preventDefault?.();
            event?.stopPropagation?.();

            const modal=document.getElementById("gx-welcome-modal");
            const form=document.getElementById("gx-welcome-form");
            const result=document.getElementById("gx-welcome-result");
            const actions=document.getElementById("gx-welcome-existing-actions");
            const submit=document.getElementById("gx-welcome-submit");
            const trigger=gxWelcomeTrigger();
            const shell=document.getElementById('gx-welcome-morph-shell');
            if(!modal)return false;
            modal.querySelector('details').open=false;
            modal.querySelector('.gx-welcome-sheet').scrollTop=0;
            document.getElementById('gx-welcome-activate').hidden=false;

            const cycle=++gxWelcomeCycle;
            const fromRect=trigger?.getBoundingClientRect();

            /* Limpia cualquier animación de un cierre/apertura anterior.
               Así una segunda apertura no puede ser cerrada por una promesa vieja. */
            shell?.getAnimations?.().forEach(a=>a.cancel());
            modal.querySelector('.gx-welcome-sheet')?.getAnimations?.().forEach(a=>a.cancel());
            modal.querySelectorAll('.gx-welcome-sheet *').forEach(el=>{
                el.getAnimations?.().forEach(a=>{ try{ a.cancel(); }catch(_){} });
                if(el instanceof HTMLElement){
                    el.style.removeProperty('opacity');
                    el.style.removeProperty('transform');
                    el.style.removeProperty('filter');
                }
            });
            if(shell) shell.hidden=true;

            if(form) form.hidden=false;
            if(result) {
                result.className="gx-welcome-result";
                result.innerHTML="";
            }
            if(actions) actions.hidden=true;
            if(submit) {
                submit.disabled=gxWelcomePending;
                submit.querySelector('span').textContent=gxWelcomePending?'Validando solicitud…':'Solicitar mi 10%';
            }

            trigger?.classList.add('gx-welcome-source-active');
            modal.classList.remove(
                'gx-welcome-ready',
                'gx-welcome-closing',
                'gx-welcome-morphing'
            );
            modal.classList.add("show",'gx-welcome-preparing');
            modal.setAttribute("aria-hidden","false");
            document.body.style.overflow="hidden";

            requestAnimationFrame(()=>requestAnimationFrame(()=>{

if(cycle !== gxWelcomeCycle) return;
                gxAnimateWelcomeOpen(fromRect,cycle);
                setTimeout(()=>{
                    if(cycle === gxWelcomeCycle && matchMedia("(pointer:fine)").matches) {
                        document.getElementById("gx-welcome-name")?.focus({preventScroll:true});
                    }
                },700);
            }));

            return false;
        }

        async function gxCloseWelcomeRegistration(event) {
            event?.preventDefault?.();
            event?.stopPropagation?.();

            const cycle=++gxWelcomeCycle;
            const modal=document.getElementById("gx-welcome-modal");
            const sheet=modal?.querySelector('.gx-welcome-sheet');
            const shell=document.getElementById('gx-welcome-morph-shell');
            const backdrop=modal?.querySelector('.gx-welcome-backdrop');
            const trigger=gxWelcomeTrigger();
            if(!modal) return;

            const finish=()=>{
                if(cycle !== gxWelcomeCycle) return;

                shell && (shell.hidden=true);
                shell?.getAnimations?.().forEach(a=>a.cancel());
                sheet?.getAnimations?.().forEach(a=>a.cancel());
                backdrop?.getAnimations?.().forEach(a=>a.cancel());
                sheet?.querySelectorAll?.('*')?.forEach(el=>{
                    el.getAnimations?.().forEach(a=>{ try{ a.cancel(); }catch(_){} });
                    if(el instanceof HTMLElement){
                        el.style.removeProperty('opacity');
                        el.style.removeProperty('transform');
                        el.style.removeProperty('filter');
                    }
                });

                modal.classList.remove(
                    "show",
                    'gx-welcome-ready',
                    'gx-welcome-preparing',
                    'gx-welcome-morphing',
                    'gx-welcome-closing',
                    'gx-welcome-content-entering'
                );
                modal.setAttribute("aria-hidden","true");
                trigger?.classList.remove('gx-welcome-source-active');
                document.body.style.overflow="";

                /* El CTA regresa suavemente, no aparece de golpe. */
                if(
                    trigger
                    && !gxWelcomeReducedMotion()
                    && typeof trigger.animate==='function'
                ) {
                    trigger.animate([
                        {opacity:0,transform:'translateY(3px) scale(.97)'},
                        {opacity:1,transform:'translateY(0) scale(1)'}
                    ],{
                        duration:220,
                        easing:'cubic-bezier(.2,.8,.2,1)'
                    });
                }
            };

            const targetRect=trigger?.getBoundingClientRect();
            const fromRect=sheet?.getBoundingClientRect();

            if(
                !sheet
                || !shell
                || !gxWelcomeValidRect(fromRect)
                || !gxWelcomeValidRect(targetRect)
                || gxWelcomeReducedMotion()
                || typeof shell.animate!=='function'
            ) {
                finish();
                return;
            }

            modal.classList.add('gx-welcome-closing');

            /* El fondo de la página reaparece gradualmente mientras
               la tarjeta se contrae. */
            const backdropFade = backdrop?.animate?.([
                {opacity:1},
                {opacity:.66,offset:.38},
                {opacity:0}
            ],{
                duration:560,
                easing:'cubic-bezier(.4,0,.2,1)',
                fill:'forwards'
            });

            gxWelcomeSetShellRect(shell,fromRect);
            shell.hidden=false;

            const shellIn = shell.animate([
                {opacity:0},
                {opacity:1}
            ],{
                duration:150,
                easing:'ease-out',
                fill:'forwards'
            });

            const sheetOut = sheet.animate([
                {opacity:1,transform:'translateY(0) scale(1)'},
                {opacity:.36,transform:'translateY(-2px) scale(.996)',offset:.60},
                {opacity:0,transform:'translateY(-3px) scale(.994)'}
            ],{
                duration:190,
                easing:'cubic-bezier(.4,0,.7,.2)',
                fill:'forwards'
            });

            await gxWelcomeHideContent(sheet);

            try {
                await Promise.all([shellIn.finished,sheetOut.finished]);
            } catch(_) {}

            if(cycle !== gxWelcomeCycle) return;

            try {
                await shell.animate([
                    {...gxWelcomeShellKeyframe(fromRect,'24px'),opacity:1},
                    {
                        ...gxWelcomeShellKeyframe({
                            left:targetRect.left,
                            top:targetRect.top,
                            width:targetRect.width,
                            height:targetRect.height
                        },'20px'),
                        opacity:1
                    }
                ],{
                    duration:430,
                    easing:'cubic-bezier(.4,0,.2,1)',
                    fill:'forwards'
                }).finished;
            } catch(_) {}

            try { await backdropFade?.finished; } catch(_) {}

            finish();
        }


let gxWelcomePending=false;
async function gxRegistrationToLogin(activate=false){
    const name=document.getElementById('gx-welcome-name').value.trim();
    await gxCloseWelcomeRegistration();
    await openAuthSheet();
    if(!document.querySelector('#header-action-btn.gx-auth-login-visible'))return;
    if(activate){await gxOpenActivationFlow();return}
    const id=document.getElementById('login-id');
    if(name&&!id.value)id.value=name;
    window.gxSyncFloatingLabels?.();
    (id.value?document.getElementById('login-pin'):id).focus();
}

async function gxSubmitWelcomeRegistration(event){
    event?.preventDefault();
    if(gxWelcomePending)return;
    const el=id=>document.getElementById('gx-welcome-'+id);
    const form=el('form'), result=el('result'), submit=el('submit'), actions=el('existing-actions');
    const name=el('name').value.trim(), phone=el('phone').value.trim();
    const cycle=gxWelcomeCycle;
    const fail=(msg,field)=>{
        result.className='gx-welcome-result error';
        result.textContent=msg;
        field?.focus();
    };
    if(name.length<2)return fail('Escribe tu nombre completo.',el('name'));
    if(!/^[+]?[-.() 0-9]+$/.test(phone)||!/^\d{8,15}$/.test(phone.replace(/\D/g,'')))
        return fail('Revisa tu WhatsApp. En México escribe los 10 dígitos.',el('phone'));
    gxWelcomePending=true;
    submit.disabled=true;
    for(const input of form.querySelectorAll('input'))input.readOnly=true;
    submit.setAttribute('aria-busy','true');
    submit.querySelector('span').textContent='Validando solicitud…';
    result.className='gx-welcome-result';
    result.replaceChildren();
    const controller=new AbortController();
    const timeout=setTimeout(()=>controller.abort(),20000);
    try{
        const response=await fetch(GXCORE.endpoint('registro-goxion'),{
            method:'POST',headers:{'Content-Type':'application/json'},
            body:JSON.stringify({nombre:name,telefono:phone}),cache:'no-store',signal:controller.signal
        });
        const data=await response.json();
        if(!response.ok||data?.ok!==true){
            if(cycle===gxWelcomeCycle&&response.status===400&&data?.error)return fail(data.error);
            throw Error();
        }
        // El registro ya existe en el servidor. El aviso no debe bloquear la confirmación.
        if(data.status==='new'&&!data.already){
            const notify=async()=>{await notificarAdmin("pedidos","🎁 REGISTRO -10% OFF",`**Nombre:** ${name}\n**WhatsApp:** ${phone}\n**Solicitud:** ${data.request_id || "N/A"}\n\n*Validación inicial: sin coincidencias como cliente previo. El beneficio queda sujeto a alta final.*`,"7c4dff",data.request_id || "");};
            notify().catch(()=>console.warn('Aviso de registro pendiente de verificación'));
        }
        if(cycle!==gxWelcomeCycle)return;
        const states=new Map([
            ['existing',['blocked','Ya tienes una cuenta','Este WhatsApp ya está registrado. Puedes entrar a Mi Espacio o recuperar tu PIN. El 10% es para clientes nuevos.']],
            ['review',['review','Vamos a revisar tus datos','Encontramos una posible coincidencia con un registro anterior. Tu descuento está pendiente de revisión.']],
            ['already_requested',['success','Ya recibimos tu solicitud','Si se aprueba, recibirás tu GOXION ID y un código por WhatsApp. No necesitas volver a solicitarlo.']],
            ['new',['success','Solicitud recibida','Si se aprueba, recibirás tu GOXION ID y un código por WhatsApp. Úsalos para crear tu PIN.']]
        ]);
        if(!states.has(data.status))throw Error();
        const [kind,title,copy]=states.get(data.status);
        form.hidden=true;
        el('activate').hidden=kind==='blocked';
        actions.hidden=kind!=='blocked';
        result.className='gx-welcome-result '+kind;
        const head=document.createElement('strong'), body=document.createElement('span');
        head.textContent=title;body.textContent=copy;
        result.replaceChildren(head,body);
        result.focus({preventScroll:true});
        el('modal').querySelector('.gx-welcome-sheet').scrollTop=0;
        if(!gxWelcomeReducedMotion())result.animate?.([{opacity:0,transform:'translateY(5px)'},{opacity:1,transform:'none'}],{duration:260});
    }catch{
        if(cycle===gxWelcomeCycle)fail('No pudimos confirmar la solicitud. Revisa tu conexión y vuelve a intentarlo con los mismos datos.');
    }finally{
        clearTimeout(timeout);
        gxWelcomePending=false;
        for(const input of form.querySelectorAll('input'))input.readOnly=false;
        submit.removeAttribute('aria-busy');
        submit.disabled=false;
        submit.querySelector('span').textContent='Solicitar mi 10%';
    }
}

;
(() => {
        const GXCORE = window.GOXION_CORE;
const ACTIVATION_URL = GXCORE.endpoint("activar-cuenta-goxion");
    let gxActivationContext = null;
    let gxStageBusy = false, epoch=0;

    const reduceMotion26 = () =>
        Boolean(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches);

    const $ = id => document.getElementById(id);

    function gxDigits(value, max) {
        return String(value || '').replace(/\D/g, '').slice(0, max);
    }

    function gxActivationSetStatus(id, text = '', type = '') {
        const el = $(id);
        if (!el) return;
        el.textContent = text;
        el.classList.remove('is-error', 'is-ok');
        if (type) el.classList.add(type);
    }

    function gxActivationButtonLoading(button, loading, label) {
        if (!button) return;
        button.disabled = loading;
        button.classList.toggle('gx-activation-loading', loading);
        const span = button.querySelector('span');
        if (span && label) span.textContent = label;
    }

    function gxMeasureStage(stage, width) {
        if (!stage) return 360;
        const wasHidden = stage.hidden;
        const old = {
            position: stage.style.position,
            left: stage.style.left,
            top: stage.style.top,
            width: stage.style.width,
            visibility: stage.style.visibility,
            opacity: stage.style.opacity,
            pointerEvents: stage.style.pointerEvents,
            display: stage.style.display
        };
        stage.hidden = false;
        Object.assign(stage.style, {
            position: 'fixed',
            left: '-10000px',
            top: '0',
            width: `${Math.max(250, width - 44)}px`,
            visibility: 'hidden',
            opacity: '0',
            pointerEvents: 'none',
            display: 'block'
        });
        const h = Math.ceil(stage.scrollHeight || stage.getBoundingClientRect().height || 360);
        Object.assign(stage.style, old);
        stage.hidden = wasHidden;
        return h;
    }

    async function gxResizeForStage(stage) {
        const root = $('header-action-btn');
        if (!root || !root.classList.contains('gx-auth-flip-card') || !stage) return;

        const current = root.getBoundingClientRect();
        const contentHeight = gxMeasureStage(stage, current.width);
        const viewportMax = Math.max(410, window.innerHeight - 72);
        const targetHeight = Math.min(viewportMax, Math.max(410, contentHeight + 48));
        const targetTop = Math.max(36, Math.round((window.innerHeight - targetHeight) / 2));

        if (Math.abs(targetHeight - current.height) < 2 && Math.abs(targetTop - current.top) < 2) return;

        if (reduceMotion26() || !Element.prototype.animate) {
            root.style.height = `${targetHeight}px`;
            root.style.top = `${targetTop}px`;
            return;
        }

        const anim = root.animate([
            {height:`${current.height}px`, top:`${current.top}px`},
            {height:`${targetHeight}px`, top:`${targetTop}px`}
        ],{
            duration:300,
            easing:'cubic-bezier(.16,1,.3,1)',
            fill:'forwards'
        });
        await anim.finished.catch(() => {});
        root.style.height = `${targetHeight}px`;
        root.style.top = `${targetTop}px`;
        try { anim.cancel(); } catch(_) {}
    }

    async function gxSwitchStage(from, to, direction = 1) {
        if (!from || !to || from === to || gxStageBusy) return;
        gxStageBusy = true;

        const reduced = reduceMotion26() || !Element.prototype.animate;
        const enterX = 12 * direction;
        const exitX = -8 * direction;

        try {
            if (!reduced) {
                const out = from.animate([
                    {opacity:1, transform:'translate3d(0,0,0) scale(1)'},
                    {opacity:0, transform:`translate3d(${exitX}px,0,0) scale(.992)`}
                ],{
                    duration:155,
                    easing:'cubic-bezier(.4,0,.7,.2)',
                    fill:'forwards'
                });
                await out.finished.catch(() => {});
                /* Ocultamos ANTES de cancelar el fill, evitando que el
                   frame final reaparezca un instante en Safari. */
                from.hidden = true;
                try { out.cancel(); } catch(_) {}
            } else {
                from.hidden = true;
            }

            /* El destino nace invisible ANTES de quitar hidden.
               Antes ocurría al revés: Safari alcanzaba a pintarlo al 100%
               durante el resize y luego lo devolvíamos a opacity:0. */
            to.style.opacity = '0';
            to.style.transform = `translate3d(${enterX}px,0,0) scale(.992)`;
            to.style.willChange = 'transform, opacity';
            to.style.pointerEvents = 'none';
            to.hidden = false;

            const resizeTarget = to.closest?.('.gx-auth-stage') || to;

            if (reduced) {
                await gxResizeForStage(resizeTarget);
                to.style.opacity = '1';
                to.style.transform = 'translate3d(0,0,0) scale(1)';
            } else {
                /* Resize e entrada ocurren juntos. Ya no existe una
                   tarjeta vacía de ~300ms entre una etapa y la otra. */
                const resizePromise = gxResizeForStage(resizeTarget);
                const incoming = to.animate([
                    {opacity:0, transform:`translate3d(${enterX}px,0,0) scale(.992)`},
                    {opacity:1, transform:'translate3d(0,0,0) scale(1)'}
                ],{
                    duration:275,
                    easing:'cubic-bezier(.16,1,.3,1)',
                    fill:'both'
                });

                await Promise.all([
                    resizePromise,
                    incoming.finished.catch(() => {})
                ]);

                to.style.opacity = '1';
                to.style.transform = 'translate3d(0,0,0) scale(1)';
                try { incoming.cancel(); } catch(_) {}
            }

            to.style.pointerEvents = '';
            to.style.willChange = '';
            /* Se limpian en el siguiente frame cuando ya existe un estado
               pintado estable; así no hay salto al retirar los inline. */
            requestAnimationFrame(() => {
                if (!to.hidden) {
                    to.style.opacity = '';
                    to.style.transform = '';
                }
            });
        } finally {
            gxStageBusy = false;
        }
    }

    function resetTitle(){
        $('gx-auth-activation-stage').classList.remove('e3-complete');
        $('gx-auth-activation-stage').querySelector('h2').textContent='Activa tu espacio';
        $('gx-auth-activation-stage').querySelector('p').textContent='Escribe el ID y el código que recibiste por WhatsApp.';
    }
    function gxResetActivationFlow() {
        resetTitle();
        ++epoch;
        for(const input of $('gx-auth-activation-stage').querySelectorAll('input'))input.readOnly=false;
        gxActivationContext = null;
        const login = $('gx-auth-login-stage');
        const activation = $('gx-auth-activation-stage');
        const codeStep = $('gx-activation-step-code');
        const pinStep = $('gx-activation-step-pin');
        const success = $('gx-activation-success');

        if (login) login.hidden = false;
        if (activation) activation.hidden = true;
        if (codeStep) codeStep.hidden = false;
        if (pinStep) pinStep.hidden = true;
        if (success) success.hidden = true;

        ['gx-activation-id','gx-activation-code','gx-activation-pin','gx-activation-pin-confirm'].forEach(id => {
            const el = $(id); if (el) el.value = '';
        });
        if (typeof window.gxCleanupActivationFold === 'function') window.gxCleanupActivationFold();
        if (typeof window.gxSyncActivationCodeVisual === 'function') window.gxSyncActivationCodeVisual();
        if (typeof window.gxSyncFloatingLabels === 'function') window.gxSyncFloatingLabels();
        gxActivationSetStatus('gx-activation-code-status');
        gxActivationSetStatus('gx-activation-pin-status');
        $('gx-activation-progress-1')?.classList.add('is-active');
        $('gx-activation-progress-2')?.classList.remove('is-active');

        const b1 = $('gx-activation-validate');
        const b2 = $('gx-activation-finish');
        gxActivationButtonLoading(b1, false, 'Continuar');
        gxActivationButtonLoading(b2, false, 'Activar Mi Espacio');
    }

    window.gxOpenActivationFlow = async function(event) {
        event?.preventDefault?.();
        event?.stopPropagation?.();
        if (gxStageBusy) return;

        const login = $('gx-auth-login-stage');
        const activation = $('gx-auth-activation-stage');
        if (!login || !activation) return;

        const loginId = $('login-id')?.value?.trim() || '';
        gxResetActivationFlow();
        if (loginId) $('gx-activation-id').value = loginId;
        if (typeof window.gxSyncFloatingLabels === 'function') window.gxSyncFloatingLabels();
        await gxSwitchStage(login, activation, 1);
        setTimeout(() => $('gx-activation-id')?.focus({preventScroll:true}), 60);
    };

    window.gxBackToLogin = async function(event) {
        if(gxStageBusy||$('gx-activation-finish').disabled||$('gx-activation-validate').disabled)return;
        event?.preventDefault?.();
        event?.stopPropagation?.();
        if (gxStageBusy) return;
        const login = $('gx-auth-login-stage');
        const activation = $('gx-auth-activation-stage');
        if (!login || !activation) return;
        await gxSwitchStage(activation, login, -1);
    };

    window.gxValidateActivationCode = async function(event) {
        event?.preventDefault?.();
        event?.stopPropagation?.();
        const id = $('gx-activation-id')?.value?.trim() || '';
        const codeEl = $('gx-activation-code');
        const code = gxDigits(codeEl?.value, 6);
        if (codeEl) codeEl.value = code;

        if (!id) {
            gxActivationSetStatus('gx-activation-code-status','Escribe tu GOXION ID.','is-error');
            $('gx-activation-id')?.focus();
            return;
        }
        if (code.length !== 6) {
            gxActivationSetStatus('gx-activation-code-status','Tu código debe tener 6 dígitos.','is-error');
            codeEl?.focus();
            return;
        }

        const btn = $('gx-activation-validate');
        if(btn.disabled||gxStageBusy)return;
        const gen=++epoch;
        const inputs=btn.closest('.gx-activation-step').querySelectorAll('input');
        for(const input of inputs)input.readOnly=true;
        gxActivationSetStatus('gx-activation-code-status','');
        gxActivationButtonLoading(btn, true, 'Validando…');

        try {
            const response = await fetch(ACTIVATION_URL, {
                method:'POST',
                headers:{'Content-Type':'application/json'},
                body:JSON.stringify({accion:'validar_codigo',goxion_id:id,codigo:code}),
                cache:'no-store'
            });
            const data = await response.json().catch(() => ({}));
            if(gen!==epoch)return;
            if (!response.ok || data?.ok !== true) {
                throw new Error(data?.error || 'GOXION ID o código incorrecto.');
            }

            gxActivationContext = {
                goxion_id:String(data.goxion_id || id),
                codigo:code,
                nombre:String(data.nombre || '')
            };
            gxActivationSetStatus('gx-activation-code-status','');
            $('gx-activation-progress-2')?.classList.add('is-active');

            const codeStep = $('gx-activation-step-code');
            const pinStep = $('gx-activation-step-pin');
            if (typeof window.gxRunActivationConstellation === 'function') {
                try{await window.gxRunActivationConstellation(code)}catch{window.gxCleanupActivationFold?.()}
                if(gen!==epoch)return;
            } else {
                gxActivationSetStatus('gx-activation-code-status','Código confirmado.','is-ok');
            }
            /* El escenario final permanece visible DURANTE el relevo.
               Así no reaparece un frame del formulario anterior antes
               de que entre el paso de PIN. */
            await gxSwitchStage(codeStep, pinStep, 1);
            $('gx-auth-activation-stage').querySelector('h2').textContent='Crea tu PIN';
            $('gx-auth-activation-stage').querySelector('p').textContent='Elige 4 dígitos para entrar a Mi Espacio.';
            if (typeof window.gxCleanupActivationFold === 'function') window.gxCleanupActivationFold();
            setTimeout(() => $('gx-activation-pin')?.focus({preventScroll:true}), 60);
        } catch (e) {
            if(gen!==epoch)return;
            gxActivationSetStatus('gx-activation-code-status', e?.message || 'No pudimos validar tu código.', 'is-error');
        } finally {
            if(gen===epoch)for(const input of inputs)input.readOnly=false;
            if(gen===epoch)gxActivationButtonLoading(btn, false, 'Continuar');
        }
    };

    window.gxActivationBackToCode = async function(event) {
        if(gxStageBusy||$('gx-activation-finish').disabled||$('gx-activation-validate').disabled)return;
        event?.preventDefault?.();
        event?.stopPropagation?.();
        if (gxStageBusy) return;
        const codeStep = $('gx-activation-step-code');
        const pinStep = $('gx-activation-step-pin');
        $('gx-activation-progress-2')?.classList.remove('is-active');
        gxActivationSetStatus('gx-activation-pin-status');
        resetTitle();await gxSwitchStage(pinStep, codeStep, -1);
    };

    window.gxFinishActivation = async function(event) {
        event?.preventDefault?.();
        event?.stopPropagation?.();
        if (!gxActivationContext) {
            gxActivationSetStatus('gx-activation-pin-status','Primero valida tu código.','is-error');
            return;
        }

        const pinEl = $('gx-activation-pin');
        const confirmEl = $('gx-activation-pin-confirm');
        const pin = gxDigits(pinEl?.value, 4);
        const confirm = gxDigits(confirmEl?.value, 4);
        if (pinEl) pinEl.value = pin;
        if (confirmEl) confirmEl.value = confirm;

        if (pin.length !== 4) {
            gxActivationSetStatus('gx-activation-pin-status','Tu PIN debe tener 4 dígitos.','is-error');
            pinEl?.focus();
            return;
        }
        if (pin !== confirm) {
            gxActivationSetStatus('gx-activation-pin-status','Los PIN no coinciden.','is-error');
            confirmEl?.focus();
            return;
        }

        const btn = $('gx-activation-finish');
        if(btn.disabled||gxStageBusy)return;
        const gen=++epoch;
        const inputs=btn.closest('.gx-activation-step').querySelectorAll('input');
        for(const input of inputs)input.readOnly=true;
        gxActivationSetStatus('gx-activation-pin-status','');
        gxActivationButtonLoading(btn, true, 'Activando…');

        try {
            const response = await fetch(ACTIVATION_URL, {
                method:'POST',
                headers:{'Content-Type':'application/json'},
                body:JSON.stringify({
                    accion:'activar',
                    goxion_id:gxActivationContext.goxion_id,
                    codigo:gxActivationContext.codigo,
                    pin
                }),
                cache:'no-store'
            });
            const data = await response.json().catch(() => ({}));
            if(gen!==epoch)return;
            if (!response.ok || data?.ok !== true) {
                throw new Error(data?.error || 'No pudimos activar tu espacio.');
            }

            const finalId = String(data.goxion_id || gxActivationContext.goxion_id);
            gxActivationContext.goxion_id = finalId;
            const successId = $('gx-activation-success-id');
            if (successId) successId.textContent = `@${finalId}`;

            const pinStep = $('gx-activation-step-pin');
            const success = $('gx-activation-success');
            $('gx-auth-activation-stage').classList.add('e3-complete');
            await gxSwitchStage(pinStep, success, 1);
        } catch (e) {
            if(gen!==epoch)return;
            gxActivationSetStatus('gx-activation-pin-status', e?.message || 'No pudimos activar tu espacio.', 'is-error');
        } finally {
            if(gen===epoch)for(const input of inputs)input.readOnly=false;
            if(gen===epoch)gxActivationButtonLoading(btn, false, 'Activar Mi Espacio');
        }
    };

    window.gxActivationGoLogin = async function(event) {
        event?.preventDefault?.();
        event?.stopPropagation?.();
        const id = gxActivationContext?.goxion_id || '';
        const login = $('gx-auth-login-stage');
        const activation = $('gx-auth-activation-stage');
        if (!login || !activation) return;
        await gxSwitchStage(activation, login, -1);
        if ($('login-id')) $('login-id').value = id;
        if ($('login-pin')) $('login-pin').value = '';
        if (typeof window.gxSyncFloatingLabels === 'function') window.gxSyncFloatingLabels();
        setTimeout(() => $('login-pin')?.focus({preventScroll:true}), 70);
    };

    // Entrada numérica limpia sin pelear con el teclado de iOS.
    ['gx-activation-code','gx-activation-pin','gx-activation-pin-confirm'].forEach(id => {
        const el = $(id);
        el?.addEventListener('input', () => {
            const max = id === 'gx-activation-code' ? 6 : 4;
            const clean = gxDigits(el.value, max);
            if (el.value !== clean) el.value = clean;
        }, {passive:true});
    });

    // Al cerrar o abrir Mi Espacio siempre se parte del login normal.
    const baseOpen = window.openAuthSheet;
    if (typeof baseOpen === 'function') {
        window.openAuthSheet = async function(...args) {
            gxResetActivationFlow();
            return await baseOpen.apply(this,args);
        };
    }
    const baseClose = window.closeAuthSheet;
    if (typeof baseClose === 'function') {
        window.closeAuthSheet = async function(...args) {
            if(gxStageBusy)return;
            const result = await baseClose.apply(this,args);
            gxResetActivationFlow();
            return result;
        };
    }

})();
;
(function(){
    var code=document.getElementById('gx-activation-code');
    var step=document.getElementById('gx-activation-step-code');
    if(!code||!step)return;
    var shell=code.closest('.gx-auth-input-shell');
    if(!shell)return;

    if(!shell.querySelector('.gx-feral-code-visual')){
        shell.classList.add('gx-feral-code-shell');
        var visual=document.createElement('div');
        visual.className='gx-feral-code-visual';
        visual.setAttribute('aria-hidden','true');
        for(var i=0;i<6;i++){
            var slot=document.createElement('span');
            slot.className='gx-feral-code-slot';
            visual.appendChild(slot);
        }
        shell.appendChild(visual);
    }

    var visual=shell.querySelector('.gx-feral-code-visual');
    var slots=Array.prototype.slice.call(visual.querySelectorAll('.gx-feral-code-slot'));
    var activeStage=null;

    function digits(){return String(code.value||'').replace(/\D/g,'').slice(0,6)}
    function sync(){
        var v=digits();
        slots.forEach(function(slot,i){
            var ch=v[i]||'';
            if(slot.textContent!==ch){
                slot.textContent=ch;
                if(ch&&!reduced())slot.animate?.([{transform:'translateY(3px) scale(.92)'},{transform:'translateY(0) scale(1)'}],{duration:190,easing:'ease-out'});
            }
            slot.classList.toggle('is-filled',!!ch);
            slot.classList.toggle('is-current',document.activeElement===code&&i===Math.min(v.length,5)&&v.length<6);
        });
    }
    window.gxSyncActivationCodeVisual=sync;
    window.gxCleanupActivationFold=function(){
        if(activeStage){activeStage.remove();activeStage=null}
        step.classList.remove('gx-otp-fold-running');
        sync();
    };

    code.addEventListener('paste',function(event){
        const value=event.clipboardData?.getData('text')?.trim();
        if(!value||code.readOnly)return;
        event.preventDefault();
        const clean=value.replace(/[\s-]/g,'');
        if(!/^\d{6}$/.test(clean)){
            document.getElementById('gx-activation-code-status').textContent='Copia solo los 6 dígitos del código.';
            return;
        }
        code.value=clean;
        code.dispatchEvent(new Event('input',{bubbles:true}));
    });
    code.addEventListener('input',()=>{document.getElementById('gx-activation-code-status').textContent=''});
    code.addEventListener('input',sync,{passive:true});
    code.addEventListener('focus',sync,{passive:true});
    code.addEventListener('blur',sync,{passive:true});
    sync();

    function sleep(ms){return new Promise(function(resolve){setTimeout(resolve,ms*.54)})}
    function reduced(){return !!window.matchMedia&&window.matchMedia('(prefers-reduced-motion: reduce)').matches}
    function play(el,frames,options){
        var a=el.animate(frames,{...options,duration:options.duration*.54});
        return a.finished.catch(function(){}).then(function(){
            var last=frames[frames.length-1]||{};
            Object.keys(last).forEach(function(k){
                if(k==='offset'||k==='easing'||k==='composite')return;
                try{el.style[k]=last[k]}catch(_){}
            });
            try{a.cancel()}catch(_){}
        });
    }

    window.gxRunActivationConstellation=async function(raw){
        window.gxCleanupActivationFold();
        var v=String(raw||digits()).replace(/\D/g,'').slice(0,6);
        if(v.length!==6)return;
        code.blur();sync();

        var stepRect=step.getBoundingClientRect();
        var slotRects=slots.map(function(s){return s.getBoundingClientRect()});
        if(!stepRect.width||slotRects.some(function(r){return !r.width}))return;

        var stage=document.createElement('div');
        stage.className='gx-otp-fold-stage';
        activeStage=stage;

        var group=document.createElement('div');
        group.className='gx-otp-fold-group';
        stage.appendChild(group);

        var svg=document.createElementNS('http://www.w3.org/2000/svg','svg');
        svg.setAttribute('class','gx-otp-fold-lines');
        svg.setAttribute('viewBox','0 0 '+stepRect.width+' '+stepRect.height);
        group.appendChild(svg);

        var nodeSize=54;
        var startTransforms=[];
        var matrixTransforms=[];
        var nodes=slotRects.map(function(r,i){
            var n=document.createElement('div');
            n.className='gx-otp-fold-node';
            n.innerHTML='<span class="gx-otp-node-digit">'+v[i]+'</span><svg class="gx-otp-node-trace" viewBox="0 0 58 58" aria-hidden="true"><rect class="gx-otp-node-lit" x="2" y="2" width="54" height="54" rx="13" ry="13" pathLength="1"></rect><rect class="gx-otp-node-energy" x="2" y="2" width="54" height="54" rx="13" ry="13" pathLength="1"></rect></svg>';
            var centerX=r.left-stepRect.left+r.width/2;
            var centerY=r.top-stepRect.top+r.height/2;
            n.style.left=(centerX-nodeSize/2)+'px';
            n.style.top=(centerY-nodeSize/2)+'px';
            var start='translate3d(0px,0px,0) scale('+(r.width/nodeSize)+')';
            n.style.transform=start;
            startTransforms[i]=start;
            group.appendChild(n);
            return n;
        });

        var gapX=22,gapY=18;
        var gridW=nodeSize*3+gapX*2;
        var gridH=nodeSize*2+gapY;
        var cx=stepRect.width/2;
        var cy=Math.max(126,Math.min(stepRect.height-118,stepRect.height*.48));
        var left=cx-gridW/2;
        var top=cy-gridH/2;
        var targets=[
            [left,top],[left+nodeSize+gapX,top],[left+(nodeSize+gapX)*2,top],
            [left,top+nodeSize+gapY],[left+nodeSize+gapX,top+nodeSize+gapY],[left+(nodeSize+gapX)*2,top+nodeSize+gapY]
        ];
        var centers=targets.map(function(p){return[p[0]+nodeSize/2,p[1]+nodeSize/2]});

        nodes.forEach(function(n,i){
            var r=slotRects[i];
            var sx=r.left-stepRect.left+r.width/2-nodeSize/2;
            var sy=r.top-stepRect.top+r.height/2-nodeSize/2;
            matrixTransforms[i]='translate3d('+(targets[i][0]-sx)+'px,'+(targets[i][1]-sy)+'px,0) scale(1)';
        });

        /* Línea tenue + línea de energía encima. El segundo trazo es el
           que "viaja" y enciende la estructura, como en la referencia. */
        var edges=[[0,1],[1,2],[2,5],[5,4],[4,3],[3,0],[1,4]];
        var connections=edges.map(function(e){
            var base=document.createElementNS('http://www.w3.org/2000/svg','line');
            base.setAttribute('class','gx-otp-line-base');
            base.setAttribute('x1',centers[e[0]][0]);base.setAttribute('y1',centers[e[0]][1]);
            base.setAttribute('x2',centers[e[1]][0]);base.setAttribute('y2',centers[e[1]][1]);
            base.setAttribute('pathLength','1');
            base.style.strokeDasharray='1';base.style.strokeDashoffset='1';base.style.opacity='0';
            svg.appendChild(base);

            var energy=base.cloneNode(false);
            energy.setAttribute('class','gx-otp-line-energy');
            energy.style.strokeDasharray='.20 .80';energy.style.strokeDashoffset='1';energy.style.opacity='0';
            svg.appendChild(energy);
            return {base:base,energy:energy};
        });

        var final=document.createElement('div');
        final.className='gx-otp-final';
        final.style.left=(cx-33)+'px';
        final.style.top=(cy-33)+'px';
        final.innerHTML='<span class="gx-otp-final-frame"></span><span class="gx-otp-final-check"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 12.5l4.1 4.1L19 7.3"/></svg></span><i class="gx-otp-dot d1"></i><i class="gx-otp-dot d2"></i><i class="gx-otp-dot d3"></i><i class="gx-otp-dot d4"></i><span class="gx-otp-final-copy"><strong>Código verificado</strong><small>Preparando tu PIN</small></span>';
        stage.appendChild(final);

        step.appendChild(stage);
        step.classList.add('gx-otp-fold-running');

        if(reduced()||typeof Element.prototype.animate!=='function'){
            nodes.forEach(function(n){n.style.opacity='0'});
            final.style.opacity='1';final.style.transform='translate3d(0,0,0) scale(1) rotateZ(0deg)';
            var rc=final.querySelector('.gx-otp-final-copy');
            if(rc){rc.style.opacity='1';rc.style.transform='translate3d(-50%,0,0)'}
            await sleep(420);
            return;
        }

        /* 1 · Fila → matriz. */
        await Promise.all(nodes.map(function(n,i){
            var r=slotRects[i];
            var sx=r.left-stepRect.left+r.width/2-nodeSize/2;
            var sy=r.top-stepRect.top+r.height/2-nodeSize/2;
            var dx=targets[i][0]-sx,dy=targets[i][1]-sy;
            return sleep(i*16).then(function(){
                return play(n,[
                    {transform:startTransforms[i]},
                    {transform:'translate3d('+(dx*.60)+'px,'+(dy*.58-3)+'px,0) scale(.94)',offset:.60},
                    {transform:matrixTransforms[i]}
                ],{duration:470,easing:'cubic-bezier(.18,.78,.18,1)',fill:'both'});
            });
        }));

        await sleep(70);

        /* 2 · La geometría base se dibuja primero, todavía morada. */
        await Promise.all(connections.map(function(cn,i){
            return sleep(i*20).then(function(){
                return play(cn.base,[
                    {strokeDashoffset:'1',opacity:'0'},
                    {strokeDashoffset:'0',opacity:'.72'}
                ],{duration:250,easing:'cubic-bezier(.2,.8,.2,1)',fill:'both'});
            });
        }));

        /* 3 · CARGA DE NEÓN. Recorre las líneas y después el borde de
           cada nodo. Cuando pasa, deja detrás la estructura encendida. */
        var traceOrder=[0,1,2,5,4,3];
        var energyJobs=connections.map(function(cn,i){
            return sleep(i*48).then(async function(){
                await play(cn.energy,[
                    {strokeDashoffset:'1',opacity:'0'},
                    {strokeDashoffset:'.72',opacity:'1',offset:.18},
                    {strokeDashoffset:'-.20',opacity:'1',offset:.82},
                    {strokeDashoffset:'-.36',opacity:'0'}
                ],{duration:360,easing:'linear',fill:'both'});
                cn.base.style.stroke='#45ffc0';
                cn.base.style.opacity='.82';
            });
        });

        var nodeJobs=traceOrder.map(function(nodeIndex,order){
            var n=nodes[nodeIndex];
            var lit=n.querySelector('.gx-otp-node-lit');
            var energy=n.querySelector('.gx-otp-node-energy');
            return sleep(80+order*58).then(async function(){
                n.classList.add('is-verified');
                await play(energy,[
                    {strokeDashoffset:'1',opacity:'0'},
                    {strokeDashoffset:'.72',opacity:'1',offset:.18},
                    {strokeDashoffset:'-.20',opacity:'1',offset:.82},
                    {strokeDashoffset:'-.36',opacity:'0'}
                ],{duration:390,easing:'linear',fill:'both'});
                await play(lit,[{opacity:'0'},{opacity:'.92'}],{
                    duration:120,easing:'ease-out',fill:'both'
                });
            });
        });

        await Promise.all(energyJobs.concat(nodeJobs));
        await sleep(150);

        /* 4 · Un beat físico intermedio: visible, pero sin la pausa larga. */
        await play(group,[
            {transform:'translateZ(0) perspective(760px) rotateX(0deg) rotateZ(0deg) scale(1)'},
            {transform:'translateZ(0) perspective(760px) rotateX(5deg) rotateZ(3.2deg) scale(.988)',offset:.50},
            {transform:'translateZ(0) perspective(760px) rotateX(0deg) rotateZ(0deg) scale(1)'}
        ],{duration:330,easing:'cubic-bezier(.2,.72,.2,1)',fill:'both'});

        await sleep(35);

        /* 5 · Plegado continuo. */
        var lineFade=Promise.all(connections.map(function(cn,i){
            return sleep(i*7).then(function(){
                return Promise.all([
                    play(cn.base,[{opacity:'.82'},{opacity:'0'}],{duration:230,easing:'ease-in',fill:'both'}),
                    play(cn.energy,[{opacity:'0'},{opacity:'0'}],{duration:1,fill:'both'})
                ]);
            });
        }));

        var folds=Promise.all(nodes.map(function(n,i){
            var r=slotRects[i];
            var sx=r.left-stepRect.left+r.width/2-nodeSize/2;
            var sy=r.top-stepRect.top+r.height/2-nodeSize/2;
            var dx0=targets[i][0]-sx,dy0=targets[i][1]-sy;
            var dx=(cx-nodeSize/2)-sx,dy=(cy-nodeSize/2)-sy;
            var turn=(i%2===0?-1:1)*(20+i*1.6);
            var midX=dx0+(dx-dx0)*.65;
            var midY=dy0+(dy-dy0)*.65;
            return sleep(i*14).then(function(){
                return play(n,[
                    {transform:matrixTransforms[i],opacity:'1'},
                    {transform:'translate3d('+midX+'px,'+midY+'px,0) scale(.72) rotateZ('+(turn*.46)+'deg)',opacity:'.90',offset:.60},
                    {transform:'translate3d('+dx+'px,'+dy+'px,0) scale(.15) rotateZ('+turn+'deg)',opacity:'0'}
                ],{duration:470,easing:'cubic-bezier(.22,.70,.16,1)',fill:'both'});
            });
        }));

        var finalPop=sleep(175).then(function(){
            return play(final,[
                {opacity:'0',transform:'translate3d(0,0,0) scale(.58) rotateZ(-7deg)'},
                {opacity:'1',transform:'translate3d(0,0,0) scale(1.04) rotateZ(1deg)',offset:.72},
                {opacity:'1',transform:'translate3d(0,0,0) scale(1) rotateZ(0deg)'}
            ],{duration:390,easing:'cubic-bezier(.16,1,.3,1)',fill:'both'});
        });

        await Promise.all([lineFade,folds,finalPop]);

        var copy=final.querySelector('.gx-otp-final-copy');
        if(copy){
            await play(copy,[
                {opacity:'0',transform:'translate3d(-50%,4px,0)'},
                {opacity:'1',transform:'translate3d(-50%,0,0)'}
            ],{duration:170,easing:'ease-out',fill:'both'});
        }

        /* Intermedio entre las dos versiones anteriores: suficiente para
           leer el resultado, sin detener la sensación de continuidad. */
        await sleep(320);

        /* IMPORTANTE: no quitamos el stage aquí. gxSwitchStage animará
           este resultado final hacia afuera y sólo después se limpia. */
    };

})();
;

(() => {
 const by=id=>document.getElementById(id);
 window.e3Recover=async()=>{
    await openAuthSheet();
    if(by('header-action-btn').classList.contains('gx-auth-login-visible')&&by('gx-pin-recovery').hidden)await openPinRecovery();
 };
 const keys={'login-id':'login-pin','login-pin':'btn-login-submit','gx-activation-id':'gx-activation-code','gx-activation-code':'gx-activation-validate','gx-activation-pin':'gx-activation-pin-confirm','gx-activation-pin-confirm':'gx-activation-finish','gx-welcome-name':'gx-welcome-phone','gx-welcome-phone':'gx-welcome-submit'};
 for(const [id,next] of Object.entries(keys)){
    const input=by(id),target=by(next);
    input.enterKeyHint=target.tagName==='INPUT'?'next':'go';
    input.addEventListener('keydown',e=>{
        if(e.key!=='Enter'||e.isComposing||e.repeat)return;
        e.preventDefault();e.stopPropagation();
        if(target.tagName==='INPUT')target.focus();else if(!target.disabled)target.click();
    });
 }
 const login=by('btn-login-submit');
 new MutationObserver(()=>{
    login.setAttribute('aria-busy',String(login.classList.contains('gx-validating')));
    if(!matchMedia('(prefers-reduced-motion: reduce)').matches)
        login.animate?.([{transform:'scale(.975)'},{transform:'scale(1)'}],{duration:240,easing:'ease-out'});
 }).observe(login,{attributeFilter:['class']});
})();