// Los dos smokes de navegador usan la misma entrada y sesión que un operador.
// El transporte queda interceptado incluso si aparece una operación inesperada.
export async function mockPanelReads(page, token, handledElsewhere = []) {
  await page.addInitScript(() => {
    window.supabase = {};
    window.GOXION_REALTIME = {connect(){}, disconnect(){}, getStatus(){return 'SUBSCRIBED';}};
  });
  const root = {clientes:[], catalogo:[], notificaciones:[], pagos:[], estados_financieros:[]};
  const reads = new Map([
    ['admin-datos', root], ['listar_periodos',{periodos:[]}],
    ['listar_todas',{tratos:[]}], ['listar_admin',{estados:[]}],
    ['comparar_admin',{estados:[]}], ['resumen',{solicitudes:[],activaciones:[]}],
    ['listar',{solicitudes:[],notificaciones:[],beneficios:[]}],
    ['b2_listar_prorrogas',{solicitudes:[]}], ['listar_prorrogas_incumplidas',{clientes:[]}],
    ['admin-ajustes/obtener_stock_manual',{stock:[]}], ['inventario',{inventario:[]}],
    ['accesos-admin-beta/modelo',{servicios:[],componentes:[],cuentas:[],accesos:[]}],
    ['accesos-admin-beta/diagnostico',{summary:{}}]
  ]);
  await page.route('**/functions/v1/**', async route => {
    const request = route.request();
    const end = new URL(request.url()).pathname.split('/').pop();
    const headers = {'access-control-allow-origin':'*','access-control-allow-methods':'OPTIONS, POST',
      'access-control-allow-headers':'content-type, x-admin-token, authorization, apikey'};
    if (request.method() === 'OPTIONS') return route.fulfill({status:204,headers});
    if (handledElsewhere.includes(end)) return route.fallback();
    const body = request.postDataJSON() || {};
    const data = end === 'login-admin' ? {token} : reads.get(end+'/'+body.accion) || reads.get(end) || reads.get(body.accion);
    await route.fulfill({status:data ? 200 : 400, headers, contentType:'application/json',
      body:JSON.stringify(data ? {ok:true,...data} : {ok:false,error:'Operación fuera de esta prueba'})});
  });
}

export async function openPanelEditor(page, origin, feature) {
  await page.goto(origin+'/admin.html', {waitUntil:'domcontentloaded'});
  await page.getByLabel('Usuario', {exact:true}).fill('operador-de-prueba');
  await page.getByLabel('Contraseña', {exact:true}).fill('solo-para-pruebas-locales');
  await page.getByRole('button', {name:'Entrar al Admin'}).click();
  await page.locator('a[href="#gestion"]:visible').first().click();
  await page.getByRole('link', {name:'Ver mapa de funciones'}).click();
  await page.locator('[data-feature="'+feature+'"]').click();
  const dialog=page.getByRole('dialog');
  await dialog.waitFor();
  await dialog.locator('.task-controls > *, .task-editor form, .task-editor .task-list').first().waitFor();
  if(await dialog.locator('iframe').count())throw Error('La tarea debe abrir en el panel principal.');
  return dialog;
}
