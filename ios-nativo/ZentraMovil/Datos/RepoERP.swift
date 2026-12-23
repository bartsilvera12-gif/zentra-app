import Foundation

// MARK: - Modelos

enum Iva: String {
    case diez = "10%", cinco = "5%", exenta = "Exenta"

    /// El ERP manda `tipo_iva` como texto libre ("IVA 10%", "EXENTA", "5").
    ///
    /// Acá hubo un bug caro del lado web que no hay que repetir: la primera
    /// versión preguntaba si el texto contenía un "0" para decidir Exenta, y
    /// "IVA 10%" lo contiene — **todos los productos al 10% salían exentos y las
    /// facturas sin IVA**. Por eso se extrae el número y recién ahí se decide.
    static func desde(_ crudo: Any?) -> Iva {
        let t = String(describing: crudo ?? "").uppercased()
        if t.contains("EXEN") || t.contains("EXON") { return .exenta }
        let numero = t.compactMap { $0.isNumber ? $0 : nil }
        let n = Int(String(numero)) ?? 0
        if n == 10 { return .diez }
        if n == 5 { return .cinco }
        return .exenta
    }
}

struct InvProducto: Identifiable, Equatable {
    var id: String
    var nombre: String
    var sku: String
    var barras: String
    var unidad: String
    var costo: Int
    var precio: Int
    /// El de quien compra por cantidad. `nil` cuando no está cargado — ahí se
    /// cobra el de mostrador: cobrar cero sería peor que cobrar de más.
    /// El ERP todavía no lo expone; viene sólo de nuestras tablas.
    var precioMayorista: Int?
    var iva: Iva
    /// No se redondea: se vende por kilo y hay medios kilos.
    var stock: Double
    var minimo: Double
    /// El cliente lo eligió para que quede a la vista cuando el plan no
    /// alcanza para todos. Ver `Planes.visibles`.
    var fijado: Bool = false
    /// Lo que se lee bajo el nombre en el catálogo público.
    var descripcion: String = ""
    /// Si se publica en el catálogo. Nada que ver con darlo de baja: un
    /// negocio tiene insumos y envases que usa adentro y no vende.
    var enCatalogo: Bool = true
    /// El camino de la foto dentro del bucket. Vacío = sin foto.
    var imagenPath: String = ""
    /// Cuándo se cargó. Es el desempate del orden: a igualdad de fijados,
    /// quedan a la vista los que cargó primero.
    var creado: Date?
}

struct VentaLinea: Equatable {
    var nombre: String
    var qty: Double
    var precio: Int
    /// El de quien compra por cantidad. `nil` cuando no está cargado — ahí se
    /// cobra el de mostrador: cobrar cero sería peor que cobrar de más.
    /// El ERP todavía no lo expone; viene sólo de nuestras tablas.
    var precioMayorista: Int?
    var iva: Iva
}

struct Venta: Identifiable, Equatable {
    var id: String
    /// `yyyy-mm-dd`
    var iso: String
    var numero: String
    /// Quién compró. Vacío en la venta de mostrador, que no lleva cliente.
    var cliId: String = ""
    var cliente: String
    var doc: String
    var pago: String
    /// Sólo "Cobrada" o "Pendiente": es lo único que la app distingue.
    var cobrada: Bool
    var lineas: [VentaLinea]

    var total: Int {
        lineas.reduce(0) { $0 + Int((Double($1.precio) * $1.qty).rounded()) }
    }
}

struct Cliente: Identifiable, Equatable {
    var id: String
    var nombre: String
    var doc: String
    var contacto: String
    var tel: String
    var email: String
    var zona: String
    var direccion: String
    var lista: String
    var activo: Bool
}

struct Proveedor: Identifiable, Equatable {
    var id: String
    var nombre: String
    var doc: String
    var condicion: String
    var rubro: String
    var ciudad: String
    var contacto: String
    var tel: String
    var email: String
    var activo: Bool
}

struct Compra: Identifiable, Equatable {
    var id: String
    var numero: String
    /// A quién se le compró. Vacío cuando la compra no lo trae.
    var provId: String = ""
    var proveedor: String = ""
    /// El primer producto, para la fila del listado de una sola línea.
    var producto: String
    var cantidad: Double
    var costo: Int
    var iva: Iva
    var pago: String
    var pagada: Bool
    var fecha: String
    var factura: String
    /// Todo lo que se compró.
    ///
    /// Antes no estaba y la fila se armaba con los campos sueltos de arriba,
    /// que son los de la PRIMERA línea. Una compra de cuatro productos se veía
    /// como uno y por el importe de uno: los otros tres no existían en ningún
    /// lado de la app, ni en el listado ni en el total.
    var lineas: [CompraLinea] = []

    /// Lo que costó la compra, con IVA.
    ///
    /// En compras el IVA va POR ENCIMA del costo, porque el proveedor cotiza
    /// neto. Suma las líneas cuando están; si no, cae a los campos sueltos,
    /// que es lo que devuelve un ERP que manda una compra por producto.
    var total: Int {
        guard !lineas.isEmpty else {
            return Int((Double(costo) * cantidad * (1 + RepoERP.tasa(iva))).rounded())
        }
        return lineas.reduce(0) { suma, l in
            suma + Int((Double(l.costo) * l.cantidad * (1 + RepoERP.tasa(l.iva))).rounded())
        }
    }
}

struct Mensaje: Identifiable, Equatable {
    /// Identidad del mensaje, **estable entre lecturas**.
    ///
    /// Era un `UUID()` nuevo en cada parseo, y eso rompía dos cosas a la vez.
    /// El chat se relee cada 8 segundos: con ids nuevos, `nuevos != msgs`
    /// daba distinto siempre aunque no hubiera llegado nada, así que la lista
    /// se reemplazaba entera y SwiftUI rehacía todos los globos. Ahí se perdía
    /// el reproductor de audio a mitad de una nota de voz — "se corta en
    /// lugares random" era, siempre, a los 8 segundos de haberle dado play.
    ///
    /// Sale del `wamid` cuando está, que es el identificador del mensaje en
    /// WhatsApp. Cuando no —algunos avisos del sistema no lo traen— se arma
    /// con lo que no cambia entre dos lecturas del mismo mensaje.
    var id: String = UUID().uuidString
    var mio: Bool
    var texto: String
    var hora: String
    /// Cuándo se mandó. `hora` es esto mismo ya escrito; la fecha hace falta
    /// aparte para separar los días dentro de la conversación.
    var fecha: Date?
    /// "✓" entregado, "✓✓" leído. Vacío en los que llegan.
    var tick: String

    /// El id del mensaje **en WhatsApp**, no el de la base. Es el que hace falta
    /// para citarlo o reaccionarle.
    var wamid: String = ""

    /// Cuando no está vacío, esto no es un mensaje: es un emoji colgando de otro.
    var reaccion: String = ""
    /// De qué lado se dibuja la reacción: la del mensaje **al que reacciona**,
    /// no la de quien reaccionó. Si un cliente le pone un pulgar a algo que
    /// escribí yo, el emoji va a la derecha, con mi mensaje.
    var reaccionSobreMio: Bool = false

    /// Adjuntos. Sólo uno de los tres por mensaje.
    var imagen: String = ""
    var video: String = ""
    var documento: String = ""
    var audio: String = ""
    /// El texto que acompaña a una foto. Una foto con pie lleva globo; sin pie,
    /// la imagen va sola.
    var epigrafe: String = ""
    /// Cómo se llama el archivo adjunto. Un documento sin nombre es un globo
    /// que dice "Documento" y no deja saber si es el presupuesto o el catálogo.
    var archivo: String = ""
    var sticker: String = ""

    /// A qué mensaje responde éste, ya resumido para dibujarlo arriba del globo.
    var citaTexto: String = ""
    var citaMia: Bool = false
    /// El wamid del mensaje citado, para poder saltar hasta él al tocar la cita.
    /// Vacío cuando el sobre no lo trae: ahí la cita se dibuja pero no lleva.
    var citaWamid: String = ""
    var reenviado: Bool = false

    /// La ubicación que compartió el contacto, si este mensaje es una.
    var ubicacion: UbicacionCompartida?

    var esMedia: Bool { !imagen.isEmpty || !video.isEmpty || !documento.isEmpty || !audio.isEmpty }
}

/// Un punto del mapa que alguien mandó por WhatsApp.
///
/// Port de `src/lib/chat/ubicacion.ts`. El ERP guarda el mensaje con el texto
/// `[ubicación]` y las coordenadas quedan en el sobre crudo: sin leerlas, el
/// globo decía literalmente "[ubicación]" y no había forma de saber dónde era.
struct UbicacionCompartida: Equatable {
    var lat: Double
    var lng: Double
    var nombre: String
    var direccion: String

    /// Lo que se lee en el globo. El nombre del lugar si WhatsApp lo mandó, si
    /// no la dirección, y si no vino ninguno, las coordenadas: son feas pero
    /// son el dato, y con ellas se llega igual.
    var titulo: String {
        if !nombre.isEmpty { return nombre }
        if !direccion.isEmpty { return direccion }
        return String(format: "%.5f, %.5f", lat, lng)
    }

    /// El pie, cuando hay nombre y dirección y no son lo mismo.
    var detalle: String {
        (!nombre.isEmpty && !direccion.isEmpty && nombre != direccion) ? direccion : ""
    }

    var mapa: URL? {
        URL(string: "https://www.google.com/maps/search/?api=1&query=\(lat),\(lng)")
    }

    /// Las coordenadas del sobre, vengan de Meta o del puente del QR: una las
    /// mete en `whatsappInboundMessage.location` y la otra en `location`.
    static func delSobre(_ crudo: [String: Any]) -> UbicacionCompartida? {
        let raiz = (crudo["whatsappInboundMessage"] as? [String: Any])
            ?? (crudo["whatsappMessage"] as? [String: Any])
            ?? crudo
        guard let o = raiz["location"] as? [String: Any] else { return nil }
        func num(_ v: Any?) -> Double? {
            if let d = v as? Double { return d }
            if let n = v as? NSNumber { return n.doubleValue }
            if let t = v as? String { return Double(t) }
            return nil
        }
        guard let lat = num(o["latitude"]), let lng = num(o["longitude"]),
              lat.isFinite, lng.isFinite, !(lat == 0 && lng == 0)
        else { return nil }
        return UbicacionCompartida(
            lat: lat, lng: lng,
            nombre: (o["name"] as? String ?? "").trimmingCharacters(in: .whitespaces),
            direccion: (o["address"] as? String ?? "").trimmingCharacters(in: .whitespaces))
    }
}

struct FichaContacto {
    var nombre: String
    var telefono: String
    var lineas: [(String, String)]
}

/// El anuncio de Meta del que nació una conversación.
///
/// Es la atribución Click-to-WhatsApp que el ERP guarda en
/// `chat_conversation_attribution`: quien tocó una pauta en Facebook o
/// Instagram y terminó escribiendo por WhatsApp. Port del chip "Pauta ↗" del
/// inbox de escritorio.
///
/// Sólo existe si vino de un anuncio. El que escribió por su cuenta no tiene
/// ninguna, y ahí no hay nada que dibujar: no es un dato faltante.
struct Pauta {
    /// El anuncio, para abrirlo donde está publicado.
    var url: URL
    /// El titular del anuncio. Si el ERP no lo guardó, el nombre de la pauta o
    /// el de la campaña, que es lo que queda para reconocerla. Puede ser "".
    var titulo: String
    /// Cómo la clasificó el ERP: `instagram`, `facebook` o `no_identificado`.
    var red: String

    /// El rótulo corto, igual que en el inbox de escritorio.
    var rotulo: String {
        switch red {
        case "instagram": "Pauta IG"
        case "facebook": "Pauta FB"
        default: "Pauta"
        }
    }
}

/// Un canal de WhatsApp de la empresa: el número por el que sale el mensaje.
struct Canal: Identifiable, Hashable {
    var id: String
    var nombre: String
}

struct Destino: Identifiable, Hashable {
    var id: String
    var nombre: String
    var esAgente: Bool
}

/// Lo que el ERP contesta al registrar el teléfono.
struct DispositivoAlta {
    /// Si este usuario está dado de alta como **agente** de conversaciones.
    ///
    /// El ERP elige a quién mandarle el aviso de un chat por su `agent_id`. Un
    /// usuario que no es agente no tiene ninguno, así que no le va a llegar
    /// jamás un aviso de chat — por más que el interruptor esté prendido, el
    /// permiso dado y el token guardado. `nil` cuando el ERP no lo informa:
    /// entonces no se afirma nada.
    var esAgente: Bool?
}

/// Una línea de una compra. Port de `CompraLinea` en `src/lib/types.ts`.
///
/// La compra lleva varias: un remito trae seis productos del mismo proveedor y
/// con la misma factura. Cargarlos como seis compras rompe el libro de compras
/// —seis facturas con el mismo número— y el asiento contable.
struct CompraLinea: Identifiable, Equatable {
    var prodId: String
    var nombre: String
    var unidad: String
    var cantidad: Double
    /// Sin IVA: el proveedor cotiza neto y el impuesto va por encima.
    var costo: Int
    var iva: Iva

    /// `prodId` no sirve de id: el mismo producto puede ir dos veces en la
    /// misma compra, con costos distintos por lote.
    let id = UUID()

    /// Lo que suma esta línea, con su IVA.
    var subtotal: Int {
        Int((Double(costo) * cantidad * (1 + RepoERP.tasa(iva))).rounded())
    }
}

struct Chat: Identifiable, Equatable {
    var id: String
    var nombre: String
    var hora: String
    var noLeidos: Int
    var vistaPrevia: String

    /// Quién atiende la conversación: el agente asignado o, si no hay, la cola.
    ///
    /// Tres estados, no dos. `nil` es "este ERP no informa de quién es", y
    /// entonces la etiqueta no se dibuja: poner "Sin asignar" en todas sería
    /// afirmar algo que no sabemos. `.some(nil)` —acá, cadena vacía— sí es "no
    /// la tomó nadie", y eso sólo se puede decir si el ERP mandó el campo.
    var responsable: String?
    /// Si el ERP informó el campo del responsable, aunque viniera vacío.
    var informaResponsable: Bool = false

    /// La cola de atención del ERP ("Ventas", "Soporte"). Vacío es "este ERP no
    /// informa la cola", y entonces el listado no se divide en pestañas.
    ///
    /// Va aparte del responsable: el responsable es una etiqueta y la cola
    /// divide el listado, así que no pueden compartir campo.
    var cola: String = ""

    /// Cerrada en el ERP: alguien la finalizó y la tipificó.
    ///
    /// No se mezclan con las abiertas: compiten por los mismos lugares de cada
    /// tanda y taparían lo que hay que atender. Tienen su propio filtro.
    var cerrada: Bool = false
}

// MARK: - Repo

/// Lectura contra la API del ERP. Port de los mapeos de `src/lib/repo/http.ts`.
///
/// Los nombres de campo son los del ERP y no los nuestros: `stock_actual`,
/// `precio_venta`, `numero_control`. Van copiados textualmente de la
/// implementación web, que está verificada contra dos ERPs distintos.
enum RepoERP {
    /// Cuál es la fuente de datos de la empresa activa.
    ///
    /// Tener `apiUrl` es lo que distingue a una empresa con ERP propio: ahí las
    /// ventas las registra el ERP, con su numeración, su caja y su asiento
    /// contable. Sin `apiUrl` la empresa usa nuestras tablas por PostgREST.
    ///
    /// Se resuelve en cada llamada y no al arrancar: cuando se carga este
    /// archivo todavía no hubo login y no se sabe de qué empresa es quien entra.
    /// Aplica un ajuste de stock. Devuelve el stock que quedó.
    ///
    /// Con ERP no hay a dónde mandarlo: ese endpoint todavía no existe del
    /// lado de ellos, y la app lo dice en vez de fingir que guardó. Sin ERP va
    /// a nuestras tablas como movimiento, que es lo que mueve el stock.
    static func ajustarStock(
        productoId: String, tipo: String, cantidad: Double, motivo: String
    ) async throws -> Double {
        if await conErp() {
            throw ApiError.http(
                status: 501,
                mensaje: "Tu ERP todavía no acepta ajustes de stock desde la app. El cambio queda sólo en este teléfono.",
                ruta: "/inventario/ajuste")
        }
        return try await SupabaseDatos.ajustarStock(
            productoId: productoId, tipo: tipo, cantidad: cantidad, motivo: motivo)
    }

    /// Corrige un producto ya cargado.
    ///
    /// Recibe sólo lo que cambió, con los nombres de la app; acá se traduce a
    /// los del ERP. Si no cambió nada no se manda: un PATCH vacío igual
    /// cuenta como edición y pisa la fecha de modificación de otro.
    static func editarProducto(_ id: String, _ cambios: [String: Any]) async throws -> InvProducto {
        if await !conErp() {
            return try await SupabaseDatos.editarProducto(id, aColumnasLocales(cambios))
        }
        var cuerpo: [String: Any] = [:]
        if let v = cambios["nombre"] { cuerpo["nombre"] = v }
        if let v = cambios["sku"] { cuerpo["sku"] = v }
        if let v = cambios["barras"] as? String { cuerpo["codigo_barras"] = onull(v) }
        if let v = cambios["unidad"] as? String {
            cuerpo["unidad_medida"] = v.isEmpty ? "UNIDAD" : v
        }
        if let v = cambios["costo"] { cuerpo["costo_promedio"] = v }
        if let v = cambios["precio"] { cuerpo["precio_venta"] = v }
        if let v = cambios["minimo"] { cuerpo["stock_minimo"] = v }
        guard !cuerpo.isEmpty else {
            guard let p = try await producto(id) else {
                throw ApiError.http(status: 404, mensaje: "Ese producto ya no existe.",
                                    ruta: "/productos")
            }
            return p
        }
        let r = try await ApiERP.patch("/productos/\(esc(id))", cuerpo: cuerpo)
        guard let o = desenvolver(r) else {
            throw ApiError.http(status: 200, mensaje: "El ERP no devolvió el producto actualizado.",
                                ruta: "/productos")
        }
        return aProducto(o)
    }

    /// Corrige un proveedor ya cargado.
    static func editarProveedor(_ id: String, _ cambios: [String: Any]) async throws -> Proveedor {
        if await !conErp() {
            return try await SupabaseDatos.editarProveedor(id, aColumnasProveedor(cambios))
        }
        var cuerpo: [String: Any] = [:]
        if let v = cambios["nombre"] { cuerpo["nombre"] = v }
        if let v = cambios["doc"] as? String { cuerpo["ruc"] = onull(v) }
        if let v = cambios["tel"] as? String { cuerpo["telefono"] = onull(v) }
        if let v = cambios["email"] as? String { cuerpo["email"] = onull(v) }
        if let v = cambios["ciudad"] as? String { cuerpo["direccion"] = onull(v) }
        if let v = cambios["contacto"] as? String { cuerpo["contacto"] = onull(v) }
        if let v = cambios["plazoDias"] {
            cuerpo["condicion_pago"] = (v as? Int).map { $0 > 0 } == true ? "credito" : "contado"
            cuerpo["plazo_pago_dias"] = onull((v as? Int).flatMap { $0 > 0 ? $0 : nil })
        }
        guard !cuerpo.isEmpty else {
            throw ApiError.http(status: 400, mensaje: "No cambiaste nada.", ruta: "/proveedores")
        }
        let r = try await ApiERP.patch("/proveedores/\(esc(id))", cuerpo: cuerpo)
        guard let o = desenvolver(r) else {
            throw ApiError.http(status: 200, mensaje: "El ERP no devolvió el proveedor actualizado.",
                                ruta: "/proveedores")
        }
        return aProveedor(o)
    }

    /// Los nombres del ERP a las columnas de `zentra.clientes`.
    private static func aColumnasCliente(_ c: [String: Any]) -> [String: Any] {
        let equivale = [
            "ruc": "doc", "documento": "doc",
            "nombre_contacto": "contacto",
            "telefono": "tel",
            "ciudad": "zona",
            "tipo_cliente": "lista_precios",
        ]
        var r: [String: Any] = [:]
        for (k, v) in c { r[equivale[k] ?? k] = v }
        return r
    }

    /// Los nombres de la app a las columnas de `zentra.productos`.
    ///
    /// Casi todos coinciden; los que no, se traducen. `stock` no está a
    /// propósito: se mueve con un ajuste, nunca editando la fila.
    /// Sube la foto de un producto y devuelve su camino en el bucket.
    static func subirFoto(_ jpeg: Data, productoId: String) async throws -> String {
        try await SupabaseDatos.subirFoto(jpeg, productoId: productoId)
    }

    /// Sube el logo del negocio y devuelve su camino en el bucket.
    static func subirLogo(_ jpeg: Data) async throws -> String {
        try await SupabaseDatos.subirLogo(jpeg)
    }

    /// La dirección pública de una foto ya subida.
    static func urlDeFoto(_ camino: String) async -> URL? {
        guard let t = await Auth.shared.tenantActivo() else { return nil }
        return SupabaseDatos.urlDeFoto(camino, t)
    }

    // MARK: - Catálogo público
    //
    // Sólo sin ERP propio: los productos del catálogo salen de `zentra`, así
    // que una empresa con su propio ERP no tiene nada que publicar por acá.

    static func catalogo() async throws -> Catalogo {
        try await SupabaseDatos.catalogo()
    }

    static func guardarCatalogo(_ c: Catalogo) async throws {
        try await SupabaseDatos.guardarCatalogo(c)
    }

    // MARK: - Presupuestos
    //
    // Sólo sin ERP propio: con ERP, el lugar de Presupuestos en Inicio lo
    // ocupa Conversaciones y esta pantalla no se abre nunca.

    static func presupuestos() async throws -> [Presupuesto] {
        try await SupabaseDatos.presupuestos()
    }

    static func crearPresupuesto(
        clienteId: String?, cliente: Cliente?,
        lineas: [(producto: InvProducto, cantidad: Double)],
        validezDias: Int, notas: String
    ) async throws -> Presupuesto {
        try await SupabaseDatos.crearPresupuesto(
            clienteId: clienteId, cliente: cliente, lineas: lineas,
            validezDias: validezDias, notas: notas)
    }

    static func estadoPresupuesto(_ id: String, _ estado: String) async throws {
        try await SupabaseDatos.estadoPresupuesto(id, estado)
    }

    static func presupuestoConvertido(_ id: String, ventaId: String) async throws {
        try await SupabaseDatos.presupuestoConvertido(id, ventaId: ventaId)
    }

    /// Cierra el presupuesto con la venta en que se convirtió, buscando el id
    /// por el número que devolvió `crearVenta`.
    static func cerrarPresupuesto(_ id: String, numeroDeVenta: String) async throws {
        guard let ventaId = try await SupabaseDatos.idDeVentaPorNumero(numeroDeVenta) else {
            return
        }
        try await SupabaseDatos.presupuestoConvertido(id, ventaId: ventaId)
    }

    /// Fija o suelta un producto: si queda a la vista cuando el plan no
    /// alcanza para todos. Sólo tiene sentido sin ERP propio, que es donde hay
    /// tope.
    @discardableResult
    static func fijarProducto(_ id: String, _ fijado: Bool) async throws -> InvProducto {
        try await SupabaseDatos.editarProducto(id, ["fijado": fijado])
    }

    private static func aColumnasLocales(_ c: [String: Any]) -> [String: Any] {
        var r: [String: Any] = [:]
        for k in ["nombre", "sku", "barras", "unidad", "costo", "precio", "minimo",
                  "categoria", "deposito", "descripcion", "en_catalogo", "imagen_path"]
        where c[k] != nil {
            r[k] = c[k]
        }
        return r
    }

    private static func aColumnasProveedor(_ c: [String: Any]) -> [String: Any] {
        var r: [String: Any] = [:]
        for k in ["nombre", "doc", "rubro", "ciudad", "contacto", "tel", "email"]
        where c[k] != nil { r[k] = c[k] }
        if let d = c["entregaDias"] as? Int { r["entrega_dias"] = max(0, d) }
        if let p = c["plazoDias"] as? Int {
            r["credito_plazo_dias"] = p > 0 ? p : NSNull()
        }
        return r
    }

    /// Lo mismo que `conErp()`, para las pantallas.
    static func usaErp() async -> Bool { await conErp() }

    private static func conErp() async -> Bool {
        !((await Auth.shared.tenantActivo()?.apiUrl) ?? "").isEmpty
    }

    /// El inventario que se puede usar.
    ///
    /// Lo que no entra en el plan no sale de acá: no aparece en el listado, ni
    /// en el buscador, ni al armar una venta, ni en los totales del panel.
    /// Está en la base y vuelve solo el día que el plan lo permita.
    ///
    /// Se filtra acá, en el único lugar por donde pasa todo, y no en cada
    /// pantalla: siete pantallas que se acuerden cada una por su lado es
    /// siete oportunidades de que una se olvide.
    static func inventario(q: String? = nil) async throws -> [InvProducto] {
        if await !conErp() {
            return Planes.visibles(try await SupabaseDatos.inventario(),
                                   tope: await topeDeProductos())
        }
        let crudo = try await ApiERP.get("/productos", query: ["q": q]) { $0 }
        return try ApiERP.comoLista(crudo, clave: "productos", ruta: "/productos").map(aProducto)
    }

    /// Todo el inventario, escondido incluido. Sólo para la pantalla que deja
    /// elegir cuáles quedan a la vista: en cualquier otro lado sería mostrar
    /// lo que se acaba de esconder.
    static func inventarioCompleto() async throws -> [InvProducto] {
        if await conErp() { return try await inventario() }
        return try await SupabaseDatos.inventario()
    }

    /// Cuántos productos permite el plan de esta cuenta. `nil` es sin tope:
    /// con ERP propio, y con el plan que no topea.
    static func topeDeProductos() async -> Int? {
        guard let t = await Auth.shared.tenantActivo() else { return nil }
        if !t.apiUrl.isEmpty { return nil }
        return Planes.conPrueba(plan: t.plan, vence: t.vence,
                                pruebaHasta: t.pruebaHasta).plan.topeProductos
    }

    static func clientes(q: String? = nil) async throws -> [Cliente] {
        if await !conErp() { return try await SupabaseDatos.clientes() }
        let crudo = try await ApiERP.get("/clientes", query: ["q": q]) { $0 }
        return try ApiERP.comoLista(crudo, clave: "clientes", ruta: "/clientes").map(aCliente)
    }

    static func ventas(desde: String, hasta: String) async throws -> [Venta] {
        if await !conErp() { return try await SupabaseDatos.ventas(desde: desde, hasta: hasta) }
        let crudo = try await ApiERP.get("/ventas", query: ["desde": desde, "hasta": hasta]) { $0 }
        return try ApiERP.comoLista(crudo, clave: "ventas", ruta: "/ventas").map(aVenta)
    }

    static func proveedores(q: String? = nil) async throws -> [Proveedor] {
        if await !conErp() { return try await SupabaseDatos.proveedores() }
        let crudo = try await ApiERP.get("/proveedores", query: ["q": q]) { $0 }
        return try ApiERP.comoLista(crudo, clave: "proveedores", ruta: "/proveedores").map(aProveedor)
    }

    static func compras(q: String? = nil) async throws -> [Compra] {
        if await !conErp() { return try await SupabaseDatos.compras() }
        let crudo = try await ApiERP.get("/compras", query: ["q": q]) { $0 }
        return try ApiERP.comoLista(crudo, clave: "compras", ruta: "/compras").map(aCompra)
    }

    /// Conversaciones. Dos endpoints, según quién pregunta.
    ///
    /// `/mobile/asesor/conversations` trae **sólo las asignadas a esta cuenta**
    /// (`assignment: "mine"`, el mismo camino que el inbox del escritorio). Si
    /// la cuenta no es agente de ninguna cola contesta `is_agent: false`, y
    /// recién ahí se prueba `/mobile/supervision/conversations`, que trae lo que
    /// esa persona ve en la compu —el ERP recorta por rol— ni más ni menos.
    ///
    /// **Por qué no `/chat/mobile-inbox`**, que es lo que había acá: ese filtra
    /// por rol y, para un agente, suma todas las SIN ASIGNAR de sus colas. Un
    /// vendedor veía conversaciones de contabilidad y de project manager que en
    /// el ERP no le aparecen. Peor: el listado salía por rol y abrir iba por
    /// asignación, así que algunas contestaban "no autorizado" al tocarlas.
    /// Estas dos rutas usan el mismo criterio para listar y para abrir, que es
    /// lo que hace imposible el desajuste.
    ///
    /// Ninguna de las dos pagina ni trae las cerradas: contestan hasta 200
    /// abiertas de una, que es el tope del escritorio. Por eso el listado ya no
    /// ofrece "Cargar más" ni la pestaña "Cerradas" — para las cerradas hace
    /// falta una ruta nueva en el ERP.
    ///
    /// Las dos aceptan `?cola=`, pero el filtro se hace acá: como vienen todas
    /// de una, cambiar de pestaña no tiene por qué ser otro viaje.
    static func conversaciones() async throws -> [Chat] {
        // El chat es de WhatsApp y vive en el ERP. Sin ERP no hay nada que leer,
        // y decirlo es mejor que una lista vacía que parece "no tenés mensajes".
        if await !conErp() { throw ApiError.sinChat }

        let propias = try await ApiERP.crudo("/mobile/asesor/conversations")
        if !diceQueNoEsAgente(propias) {
            return try chatsDe(propias, ruta: "/mobile/asesor/conversations")
        }

        // No es agente de ninguna cola. No es "no tenés conversaciones": puede
        // ser quien supervisa, que en la compu las ve todas.
        let ajenas = try await ApiERP.crudo("/mobile/supervision/conversations")
        return try chatsDe(ajenas, ruta: "/mobile/supervision/conversations")
    }

    /// Los canales de WhatsApp de la empresa: por cuál número sale el mensaje.
    ///
    /// Vienen en la misma respuesta del listado, así que no es un viaje más.
    static func canales() async throws -> [Canal] {
        if await !conErp() { return [] }
        let crudo = try await ApiERP.crudo("/mobile/asesor/conversations")
        var nivel: Any = crudo
        if let o = nivel as? [String: Any], let d = o["data"] { nivel = d }
        let filas = (nivel as? [String: Any])?["channels"] as? [[String: Any]] ?? []
        return filas.compactMap { c in
            let id = texto(c["id"])
            guard !id.isEmpty else { return nil }
            return Canal(id: id, nombre: noVacio(c["nombre"]) ?? "Canal")
        }
    }

    /// Abre (o reabre) una conversación con un número suelto y devuelve su id.
    ///
    /// El ERP crea el contacto si no existe, deja la conversación en modo
    /// humano —sin bot— y se la asigna a quien la empieza.
    static func iniciarConversacion(telefono: String, nombre: String,
                                    canal: String) async throws -> String {
        var cuerpo: [String: Any] = ["channelId": canal, "phone": telefono]
        let n = nombre.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty { cuerpo["name"] = n }

        let crudo = try await ApiERP.post("/chat/conversations/start", cuerpo: cuerpo)
        guard let o = crudo as? [String: Any],
              let id = noVacio(o["conversation_id"])
        else {
            throw ApiError.http(status: 200,
                                mensaje: noVacio((crudo as? [String: Any])?["error"])
                                    ?? "El ERP no devolvió la conversación.",
                                ruta: "/chat/conversations/start")
        }
        return id
    }

    /// `is_agent: false` llega suelto o dentro de `data`, según la ruta.
    private static func diceQueNoEsAgente(_ crudo: Any) -> Bool {
        guard let o = crudo as? [String: Any] else { return false }
        let dentro = (o["data"] as? [String: Any])?["is_agent"] as? Bool
        return (dentro ?? o["is_agent"] as? Bool) == false
    }

    /// Arma los chats y les pega el nombre de la cola.
    ///
    /// Estas rutas mandan `queue_id` en cada conversación y el catálogo de colas
    /// aparte, en `queues`. El id solo no sirve para dividir el listado —serían
    /// pestañas con un UUID por nombre—, así que se cruza acá y se deja en
    /// `queue_nombre`, que es uno de los nombres que `aChat` ya sabe leer.
    ///
    /// Va en `queue_nombre` y no en `cola_nombre` a propósito: `cola_nombre` es
    /// además de dónde sale la etiqueta de quién atiende, y por la ruta del
    /// asesor **todas** son suyas. Poner ahí la cola dibujaría "Ventas" debajo
    /// de cada fila como si fuera el responsable.
    private static func chatsDe(_ crudo: Any, ruta: String) throws -> [Chat] {
        var nivel = crudo
        if let o = nivel as? [String: Any], let d = o["data"] { nivel = d }

        var nombrePorCola: [String: String] = [:]
        for q in (nivel as? [String: Any])?["queues"] as? [[String: Any]] ?? [] {
            let id = texto(q["id"])
            let nombre = noVacio(q["nombre"]) ?? ""
            if !id.isEmpty, !nombre.isEmpty { nombrePorCola[id] = nombre }
        }

        return try ApiERP.comoLista(crudo, clave: "conversations", ruta: ruta).map { fila in
            var c = fila
            if c["cola_nombre"] == nil, c["queue_nombre"] == nil,
               let n = nombrePorCola[texto(c["queue_id"])] {
                c["queue_nombre"] = n
            }
            return aChat(c)
        }
    }

    /// Guarda el token de Firebase de este teléfono para el usuario de la sesión.
    /// Se llama en cada entrada: el token cambia al reinstalar la app.
    @discardableResult
    static func registrarDispositivo(_ token: String) async throws -> DispositivoAlta {
        if await !conErp() {
            try await SupabaseDatos.registrarDispositivo(token)
            // Sin ERP no hay colas de atención, así que no hay `is_agent` que
            // informar. `nil` es "no lo sé", que es la verdad acá: no es que
            // esta persona no sea agente, es que el concepto no aplica.
            return DispositivoAlta(esAgente: nil)
        }
        let r = try await ApiERP.post("/cc/agent/device-token", cuerpo: [
            "fcm_token": token, "platform": "ios",
            "app_version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0",
        ])
        let o = (r as? [String: Any])?["data"] as? [String: Any] ?? (r as? [String: Any]) ?? [:]
        return DispositivoAlta(esAgente: (o["is_agent"] as? Bool) ?? (o["es_agente"] as? Bool))
    }

    static func bajaDispositivo(_ token: String) async throws {
        if await !conErp() {
            return try await SupabaseDatos.bajaDispositivo(token)
        }
        _ = try await ApiERP.post("/cc/agent/device-token/deactivate",
                                  cuerpo: ["fcm_token": token])
    }

    static func cliente(_ id: String) async throws -> Cliente? {
        let crudo = try await ApiERP.get("/clientes/\(esc(id))") { $0 }
        guard let o = desenvolver(crudo) else { return nil }
        return aCliente(o)
    }

    static func producto(_ id: String) async throws -> InvProducto? {
        let crudo = try await ApiERP.get("/productos/\(esc(id))") { $0 }
        guard let o = desenvolver(crudo) else { return nil }
        return aProducto(o)
    }

    static func venta(_ id: String) async throws -> Venta? {
        let crudo = try await ApiERP.get("/ventas/\(esc(id))") { $0 }
        guard let o = desenvolver(crudo) else { return nil }
        return aVenta(o)
    }

    /// Alta de cliente. Lleva clave de intento: si se reintenta sin señal, no
    /// se crea el mismo cliente dos veces.
    static func crearCliente(_ campos: [String: Any]) async throws -> Cliente {
        // El formulario habla en los nombres del ERP. Nuestras tablas usan
        // otros: `ruc` es `doc`, `telefono` es `tel`, `ciudad` es `zona`.
        // Mandarlos tal cual hacía que PostgREST rechazara la fila entera con
        // "Could not find the 'ciudad' column", así que un cliente con RUC no
        // se podía cargar en la instalación pública.
        if await !conErp() {
            return try await SupabaseDatos.crearCliente(aColumnasCliente(campos))
        }
        let r = try await ApiERP.post("/clientes", cuerpo: campos,
                                      idempotencia: UUID().uuidString)
        return aCliente(desenvolver(r) ?? [:])
    }

    /// Consulta de RUC/CI en la SET. nil si no se encuentra.
    ///
    /// El servicio lo expone el ERP. Sin ERP no hay a quién preguntarle, y se
    /// dice: antes salía igual al ERP y contestaba "El ERP respondió 404" a
    /// alguien que no tiene ninguno.
    ///
    /// **Acá no se inventa un nombre.** La implementación de Android sin ERP
    /// devuelve "COMERCIAL 80012345 S.A." como marcador, y ese nombre termina
    /// guardado en el cliente y después impreso en una factura. Una razón
    /// social inventada es peor que un campo vacío: el campo vacío se nota.
    static func consultarSet(_ doc: String) async throws -> (razonSocial: String, activo: Bool)? {
        if await !conErp() {
            throw ApiError.http(
                status: 501,
                mensaje: "La consulta a la SET la hace el ERP, y esta instalación no tiene uno. Escribí el nombre a mano.",
                ruta: "/set")
        }
        // Dos rutas, porque los ERPs no se pusieron de acuerdo.
        //
        // `docs/API-ERP.md` documenta `GET /set/:doc`, y es la que la app
        // viene llamando. Pero el ERP de Amasso —el unico donde encontre la
        // consulta implementada de verdad— expone
        // `GET /set/consulta-ruc?ruc=…`, que llama al servicio de la DNIT con
        // la clave del contribuyente. Contra ese, la documentada da 404, y el
        // boton de la SET del alta de cliente nunca funciono ahi.
        //
        // Se prueba la documentada primero y la otra despues. Un 404 o un 501
        // no es una respuesta: es "esta ruta no existe aca". Cualquier otro
        // error se deja pasar, porque si contesto pero mal, el problema es ese.
        let crudo: Any
        do {
            crudo = try await ApiERP.get("/set/\(esc(doc))") { $0 }
        } catch let e as ApiError {
            guard case .http(let status, _, _) = e, [404, 405, 501].contains(status) else { throw e }
            crudo = try await ApiERP.get("/set/consulta-ruc", query: ["ruc": doc]) { $0 }
        }

        guard let o = desenvolver(crudo),
              let razon = primero(o["razonSocial"], o["razon_social"], o["nombre"])
        else { return nil }

        // La forma documentada trae `activo` como booleano; la de la DNIT trae
        // `estado` como texto: "ACTIVO", "SUSPENSION TEMPORAL", "CANCELADO".
        // Si no dice nada se asume activo: un proveedor que factura y que
        // nosotros marcamos suspendido por una respuesta incompleta es peor
        // que uno suspendido que figura normal.
        let activo: Bool
        if let b = o["activo"] as? Bool {
            activo = b
        } else if let estado = o["estado"] as? String {
            activo = estado.uppercased().contains("ACTIVO")
        } else {
            activo = true
        }
        return (razon, activo)
    }

    /// Mensajes de una conversación. Dos endpoints, igual que el listado.
    ///
    /// El mismo par de rutas que el listado, en el mismo orden.
    ///
    /// Primero la del asesor, que exige que la conversación esté **asignada** a
    /// quien pregunta; si contesta que no (401/403/404), la de supervisión, que
    /// valida el alcance del escritorio. Es la misma pareja que usa
    /// `conversaciones`, y tiene que seguir siéndolo: con el listado saliendo
    /// de una y la apertura de la otra, aparecían conversaciones que al tocarlas
    /// contestaban "no autorizado".
    ///
    /// Un error de forma no se tapa con el respaldo: si el endpoint contestó
    /// pero con otra estructura, el problema es ese y hay que verlo.
    static func mensajes(_ chatId: String) async throws -> [Mensaje] {
        try await conversacion(chatId).mensajes
    }

    /// Los mensajes y de qué número son. El teléfono viene en la misma
    /// respuesta, así que pedirlo aparte sería una vuelta al servidor por un
    /// dato que ya está arriba de la pantalla.
    static func conversacion(_ chatId: String) async throws
        -> (mensajes: [Mensaje], telefono: String) {
        do {
            let crudo = try await ApiERP.crudo("/mobile/asesor/conversations/\(esc(chatId))")
            return (mensajesDe(crudo), telefonoDe(crudo))
        } catch let e as ApiError {
            if case .http(let status, _, _) = e, ![401, 403, 404].contains(status) { throw e }
        }
        let crudo = try await ApiERP.crudo("/mobile/supervision/conversations/\(esc(chatId))")
        return (mensajesDe(crudo), telefonoDe(crudo))
    }

    /// Los mensajes de la respuesta, venga del endpoint que venga: uno los
    /// manda sueltos y el otro adentro de `data`.
    private static func mensajesDe(_ crudo: Any) -> [Mensaje] {
        var nivel = crudo
        if let o = nivel as? [String: Any], let d = o["data"] { nivel = d }
        let msgs = (nivel as? [String: Any])?["messages"] as? [[String: Any]] ?? []
        return msgs.compactMap(aMensaje)
    }

    /// El número del contacto, del mismo sobre.
    private static func telefonoDe(_ crudo: Any) -> String {
        var nivel = crudo
        if let o = nivel as? [String: Any], let d = o["data"] { nivel = d }
        let conv = (nivel as? [String: Any])?["conversation"] as? [String: Any]
        return primero(conv?["contact_telefono"], conv?["contact_phone"]) ?? ""
    }

    /// Manda un mensaje. Con `cita` responde a uno puntual, como el "Responder"
    /// de WhatsApp.
    ///
    /// El `wamid` va a WhatsApp y es lo que hace que del otro lado se vea el
    /// mensaje citado arriba de la respuesta. El contexto es el resumen con el
    /// que el ERP la dibuja en su pantalla sin ir a buscar el mensaje.
    static func enviarMensaje(
        _ chatId: String, texto: String,
        cita: (wamid: String, texto: String, mio: Bool)? = nil
    ) async throws {
        var cuerpo: [String: Any] = ["message": texto]
        if let cita, !cita.wamid.isEmpty {
            cuerpo["reply_to_wamid"] = cita.wamid
            cuerpo["reply_context"] = [
                "wa_message_id": cita.wamid,
                "from_me": cita.mio,
                "preview": String(cita.texto.prefix(160)),
            ]
        }
        do {
            _ = try await ApiERP.post("/mobile/asesor/conversations/\(esc(chatId))/send",
                                      cuerpo: cuerpo)
            return
        } catch let e as ApiError {
            // Mismo criterio que para leerla: si la ruta del asesor dice que no
            // es suya, se prueba la del escritorio, que valida el alcance de
            // supervisión. Reintentar es seguro: un 401/403/404 es un pedido
            // rechazado, no uno a medio mandar.
            if case .http(let status, _, _) = e, ![401, 403, 404].contains(status) { throw e }
        }
        cuerpo["conversation_id"] = chatId
        _ = try await ApiERP.post("/chat/send", cuerpo: cuerpo)
    }

    /// Manda una foto, un video o un documento, con su pie opcional.
    static func enviarArchivo(
        _ chatId: String, datos: Data, nombre: String, tipo: String, pie: String = ""
    ) async throws {
        try await ApiERP.subir("/mobile/asesor/conversations/\(esc(chatId))/send-media",
                               datos: datos, nombre: nombre, tipo: tipo,
                               campos: pie.isEmpty ? [:] : ["caption": pie])
    }

    /// Reacciona con un emoji. Con `emoji` vacío la saca, que es como lo
    /// entiende WhatsApp. El `wamid` es el id del mensaje en WhatsApp, no el
    /// de la base.
    static func reaccionar(_ chatId: String, wamid: String, emoji: String) async throws {
        _ = try await ApiERP.post("/mobile/asesor/conversations/\(esc(chatId))/react",
                                  cuerpo: ["target_wa_message_id": wamid, "emoji": emoji])
    }

    /// Marcar como leído: alcanza con abrir la conversación. Si falla no se
    /// avisa — el contador baja en el próximo intento y no es para molestar.
    static func marcarLeido(_ chatId: String) async {
        _ = try? await ApiERP.crudo("/mobile/asesor/conversations/\(esc(chatId))")
    }

    /// A dónde se puede transferir: las colas y los agentes que esta persona
    /// alcanza.
    static func destinos(_ chatId: String) async -> (colas: [Destino], agentes: [Destino]) {
        guard let r = try? await ApiERP.crudo(
            "/mobile/asesor/conversations/\(esc(chatId))/transfer") as? [String: Any]
        else { return ([], []) }
        let nivel = (r["data"] as? [String: Any]) ?? r

        func leer(_ clave: String, agente: Bool) -> [Destino] {
            let filas = (nivel[clave] as? [[String: Any]]) ?? []
            return filas.compactMap { f in
                // Una cola apagada no es un destino válido.
                if !agente, (f["is_active"] as? Bool) == false { return nil }
                let id = texto(f["id"])
                guard !id.isEmpty else { return nil }
                return Destino(id: id,
                               nombre: primero(f["nombre"], f["name"]) ?? "Sin nombre",
                               esAgente: agente)
            }
        }
        return (leer("queues", agente: false), leer("agents", agente: true))
    }

    /// Transferir: a una cola, o a un agente concreto. Uno de los dos.
    static func transferir(_ chatId: String, a destino: Destino) async throws {
        let cuerpo: [String: Any] = destino.esAgente
            ? ["agent_id": destino.id] : ["queue_id": destino.id]
        _ = try await ApiERP.post("/mobile/asesor/conversations/\(esc(chatId))/transfer",
                                  cuerpo: cuerpo)
    }

    /// Quién es el contacto. `nil` cuando el ERP no tiene ficha para esa
    /// conversación; un error de red o permisos se lanza, para que la pantalla
    /// lo diga en vez de esconderlo detrás de una ficha vacía.
    static func fichaContacto(_ chatId: String) async throws -> FichaContacto? {
        let crudo = try await ApiERP.crudo("/chat/contactos/ficha",
                                           query: ["conversation_id": chatId])
        // El ERP contesta `{ ok, ficha: { contacto, cliente, … } }`. Antes acá
        // se abría sólo `data`/`contacto`, que no existen en esta ruta: la
        // ficha llegaba entera y se descartaba, y la pantalla decía que el ERP
        // no tenía ficha para el contacto. La tenía.
        guard let raiz = crudo as? [String: Any] else { return nil }
        let f = (raiz["ficha"] as? [String: Any]) ?? (raiz["data"] as? [String: Any]) ?? raiz
        let c = (f["contacto"] as? [String: Any]) ?? f
        let cliente = f["cliente"] as? [String: Any]

        let nombreContacto = primero(c["nombre"], c["nombre_contacto"], c["razon_social"]) ?? ""
        let tel = primero(c["telefono_real"], c["telefono"], c["phone"]) ?? ""
        // El nombre del cliente manda sobre el del contacto: el contacto se
        // llama como se puso en WhatsApp, y el cliente es quien figura en el
        // sistema. Si no está vinculado, queda el de WhatsApp.
        let nombre = noVacio(cliente?["nombre"]) ?? nombreContacto
        guard !nombre.isEmpty || !tel.isEmpty else { return nil }

        var lineas: [(String, String)] = []
        if let cl = cliente {
            for (k, etiqueta) in [("ruc", "RUC"), ("email", "Correo"),
                                  ("telefono_secundario", "Otro teléfono"),
                                  ("direccion", "Dirección"), ("ciudad", "Ciudad")] {
                if let v = noVacio(cl[k]) { lineas.append((etiqueta, v)) }
            }
        } else {
            lineas.append(("Cliente", "Sin vincular"))
        }
        if let t = f["ultima_tipificacion"] as? [String: Any],
           let v = primero(t["nombre"], t["etiqueta"], t["codigo"]) {
            lineas.append(("Última tipificación", v))
        }
        if let convs = f["conversaciones"] as? [[String: Any]], convs.count > 1 {
            lineas.append(("Conversaciones", "\(convs.count)"))
        }
        return FichaContacto(nombre: nombre.isEmpty ? tel : nombre, telefono: tel, lineas: lineas)
    }

    /// De qué anuncio vino esta conversación, o `nil` si no vino de ninguno.
    ///
    /// Misma ruta que usa el inbox del ERP para el chip "Pauta ↗".
    ///
    /// No tira nunca, a propósito. El ERP contesta `data: null` tanto para un
    /// contacto que escribió por su cuenta como para un tenant donde la tabla
    /// de atribución no existe, y en los dos casos lo correcto es lo mismo: no
    /// dibujar la franja. Un error acá tampoco puede tapar el chat, que es lo
    /// que la persona vino a ver.
    static func pauta(_ chatId: String) async -> Pauta? {
        guard let crudo = try? await ApiERP.crudo("/chat/conversation-attribution",
                                                  query: ["conversation_id": chatId]),
              let envoltorio = crudo as? [String: Any]
        else { return nil }

        let d = (envoltorio["data"] as? [String: Any]) ?? envoltorio
        guard let link = noVacio(d["source_url"]), let url = URL(string: link) else { return nil }

        return Pauta(url: url,
                     titulo: primero(d["headline"], d["ad_name"], d["campaign_name"]) ?? "",
                     red: noVacio(d["red"]) ?? "no_identificado")
    }

    /// Los marcadores que el ERP guarda como texto cuando llega un adjunto sin
    /// pie: `[imagen]`, `[audio]`, `[video]`, `[sticker]`, `[ubicación]` y
    /// `[documento] nombre.pdf`.
    ///
    /// No son texto del mensaje: son la forma que tiene el ERP de dejar algo
    /// escrito en el renglón del inbox cuando no hay nada que escribir. La app
    /// los mostraba crudos, con corchetes y todo, debajo de la foto que ya se
    /// veía. Acá se traducen: vacío donde el globo ya dibuja el adjunto, y una
    /// palabra legible donde lo único que hay es el renglón —la cita de un
    /// mensaje, por ejemplo—.
    ///
    /// Nombres en español porque así los escribe el ERP, en los dos webhooks.
    static func sinMarcador(_ texto: String, paraCita: Bool = false) -> String {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        let palabras = ["[imagen]": "Foto", "[video]": "Video", "[audio]": "Audio",
                        "[sticker]": "Sticker", "[ubicación]": "Ubicación"]
        if let p = palabras[t.lowercased()] { return paraCita ? p : "" }
        // `[documento] contrato.pdf`: el nombre sí sirve, el marcador no.
        if t.lowercased().hasPrefix("[documento]") {
            let nombre = String(t.dropFirst("[documento]".count))
                .trimmingCharacters(in: .whitespaces)
            if paraCita { return nombre.isEmpty ? "Documento" : nombre }
            return nombre
        }
        return texto
    }

    /// El pie de una foto, de un video o de un audio, sacado del contenido.
    ///
    /// Cuando hay archivo, el ERP guarda el contenido así:
    ///
    ///     Imagen: Holaaaa
    ///     https://…/foto.jpg
    ///
    /// y sin pie, `Imagen enviada` y la dirección. Acá se descartaba el
    /// contenido entero en cuanto había una dirección, con lo cual el mensaje
    /// que se mandó junto con la foto no aparecía en ningún lado — se veía en
    /// el inbox de escritorio y no en el teléfono.
    ///
    /// Se tiran las líneas que son la dirección y el rótulo del tipo; lo que
    /// queda es lo que la persona escribió. En el documento la primera línea es
    /// el nombre del archivo, que ya se muestra aparte.
    static func pieDeContenido(_ contenido: String) -> String {
        var lineas = contenido
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.lowercased().hasPrefix("http") }
        guard var primera = lineas.first else { return "" }

        // "Imagen enviada", "Audio recibido"…: es el rótulo, no un pie.
        let sueltos = ["imagen enviada", "imagen recibida", "video enviado", "video recibido",
                       "audio enviado", "audio recibido", "documento enviado",
                       "documento recibido", "archivo enviado", "archivo recibido"]
        if sueltos.contains(primera.lowercased()) {
            lineas.removeFirst()
            return lineas.joined(separator: "\n")
        }
        for rotulo in ["Imagen: ", "Video: ", "Audio: ", "Archivo: "] {
            guard primera.hasPrefix(rotulo) else { continue }
            primera = String(primera.dropFirst(rotulo.count))
            lineas[0] = primera
            return lineas.joined(separator: "\n")
        }
        // El documento trae el nombre del archivo en la primera línea, y eso ya
        // lo dibuja la tarjeta del documento.
        if primera.hasPrefix("Documento: ") {
            lineas.removeFirst()
            return lineas.joined(separator: "\n")
        }
        return lineas.joined(separator: "\n")
    }

    private static func esc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? s
    }

    /// Saca el objeto venga pelado, en `data`, o anidado bajo su nombre.
    private static func desenvolver(_ crudo: Any) -> [String: Any]? {
        guard var o = crudo as? [String: Any] else { return nil }
        if let d = o["data"] as? [String: Any] { o = d }
        for k in ["cliente", "producto", "venta", "conversation", "usuario"] {
            if let dentro = o[k] as? [String: Any] { return dentro }
        }
        return o.isEmpty ? nil : o
    }

    // MARK: - Escrituras que el ERP ya acepta
    //
    // Hasta hace unos dias estas tres figuraban como `pendiente()` y los
    // formularios guardaban en memoria. Ya no: ahora se registran de verdad.

    /// Un campo opcional del cuerpo JSON.
    ///
    /// El ERP distingue "no mandado" de "vacío": un `""` puede pisar un dato que
    /// ya tenía, y `null` es lo que entiende como "sin valor". Va en un helper
    /// porque escrito como ternario, Swift no sabe inferir el tipo entre
    /// `NSNull` y `String` y el diccionario entero deja de compilar.
    private static func onull(_ v: String) -> Any {
        v.trimmingCharacters(in: .whitespaces).isEmpty ? NSNull() : v
    }

    private static func onull(_ v: Int?) -> Any { v.map { $0 as Any } ?? NSNull() }

    struct Opcion: Identifiable, Hashable {
        var id: String
        var nombre: String
    }

    /// Catálogos auxiliares del ERP. Si fallan se devuelve vacío en vez de
    /// tirar la pantalla: un producto sin categoría se muestra igual.
    static func catalogo(_ ruta: String, _ clave: String) async -> [Opcion] {
        guard let crudo = try? await ApiERP.crudo(ruta),
              let filas = try? ApiERP.comoLista(crudo, clave: clave, ruta: ruta)
        else { return [] }
        return filas.compactMap { f in
            let id = texto(f["id"])
            guard !id.isEmpty else { return nil }
            return Opcion(id: id, nombre: noVacio(f["nombre"]) ?? id)
        }
    }

    static func categorias() async -> [Opcion] {
        await catalogo("/inventario/categorias", "categorias")
    }
    static func ubicaciones() async -> [Opcion] {
        await catalogo("/inventario/ubicaciones", "ubicaciones")
    }
    static func categoriasProveedor() async -> [Opcion] {
        await catalogo("/proveedores/categorias", "categorias")
    }

    /// Las cuentas del plan contable, para asentar una compra.
    static func cuentasContables() async -> [Opcion] {
        guard let crudo = try? await ApiERP.crudo("/plan-cuentas/opciones"),
              let filas = try? ApiERP.comoLista(crudo, clave: "cuentas",
                                                ruta: "/plan-cuentas/opciones")
        else { return [] }
        return filas.compactMap { c in
            let id = texto(c["id"])
            guard !id.isEmpty else { return nil }
            let codigo = noVacio(c["cuenta"]) ?? ""
            let nombre = noVacio(c["denominacion"]) ?? "(sin denominación)"
            return Opcion(id: id, nombre: codigo.isEmpty ? nombre : "\(codigo) · \(nombre)")
        }
    }

    static func crearProducto(
        nombre: String, sku: String, barras: String, unidad: String,
        costo: Int, precio: Int, stockInicial: Double, minimo: Double,
        categoriaId: String?, ubicacionId: String?
    ) async throws -> InvProducto {
        // Sin ERP el alta va a nuestras tablas, igual que la lectura. Faltaba
        // esta línea: el alta salía siempre al ERP, en la instalación pública
        // contestaba 401 y el producto no se guardaba en ninguna parte.
        if await !conErp() {
            return try await SupabaseDatos.crearProducto(
                nombre: nombre, sku: sku, barras: barras, unidad: unidad,
                costo: costo, precio: precio, stockInicial: stockInicial,
                minimo: minimo, categoria: categoriaId ?? "", deposito: ubicacionId ?? "")
        }
        var cuerpo: [String: Any] = [
            "nombre": nombre, "sku": sku,
            "codigo_barras": onull(barras),
            "unidad_medida": unidad.isEmpty ? "UNIDAD" : unidad,
            "costo_promedio": costo, "precio_venta": precio,
            "stock_actual": stockInicial, "stock_minimo": minimo,
            "metodo_valuacion": "CPP",
        ]
        if let categoriaId, !categoriaId.isEmpty { cuerpo["categoria_principal_id"] = categoriaId }
        if let ubicacionId, !ubicacionId.isEmpty { cuerpo["ubicacion_principal_id"] = ubicacionId }

        let r = try await ApiERP.post("/productos", cuerpo: cuerpo)
        guard let o = desenvolver(r) else {
            throw ApiError.http(status: 200, mensaje: "El ERP no devolvió el producto creado.",
                                ruta: "/productos")
        }
        return aProducto(o)
    }

    static func crearProveedor(
        nombre: String, ruc: String, tel: String, email: String,
        direccion: String, contacto: String, credito: Bool, plazoDias: Int,
        categoriaIds: [String], entregaDias: Int = 1
    ) async throws -> Proveedor {
        if await !conErp() {
            return try await SupabaseDatos.crearProveedor(
                nombre: nombre, doc: ruc, rubro: categoriaIds.joined(separator: ", "),
                ciudad: direccion, contacto: contacto, tel: tel, email: email,
                entregaDias: entregaDias, creditoPlazoDias: credito ? plazoDias : nil)
        }
        let cuerpo: [String: Any] = [
            "nombre": nombre,
            "ruc": onull(ruc),
            "telefono": onull(tel),
            "email": onull(email),
            "direccion": onull(direccion),
            "contacto": onull(contacto),
            "condicion_pago": credito ? "credito" : "contado",
            "plazo_pago_dias": onull(credito ? plazoDias : nil),
            "categoria_ids": categoriaIds,
        ]
        let r = try await ApiERP.post("/proveedores", cuerpo: cuerpo)
        guard let o = desenvolver(r) else {
            throw ApiError.http(status: 200, mensaje: "El ERP no devolvió el proveedor creado.",
                                ruta: "/proveedores")
        }
        return aProveedor(o)
    }

    /// Registra la compra. Las dos cuentas son del ERP y no decorativas: sin
    /// ellas no puede asentar el movimiento contable, y lo rechaza.
    static func crearCompra(
        provId: String, provNombre: String,
        lineas: [CompraLinea],
        credito: Bool, plazoDias: Int, cuotas: Int,
        timbrado: String, comprobante: String,
        cuentaContableId: String, cuentaPagoId: String,
        moneda: String = "PYG", tipoCambio: Double = 1
    ) async throws -> Compra {
        guard !lineas.isEmpty else {
            throw ApiError.http(
                status: 400,
                mensaje: "Agregá al menos un producto a la compra.",
                ruta: "/compras")
        }
        // Sin ERP la compra va a nuestras tablas, igual que el resto.
        if await !conErp() {
            let numero = try await SupabaseDatos.crearCompra(
                provId: provId, lineas: lineas,
                credito: credito, plazoDias: plazoDias, cuotas: cuotas,
                timbrado: timbrado, comprobante: comprobante,
                moneda: moneda, tipoCambio: tipoCambio)
            let primera = lineas[0]
            return Compra(
                id: numero, numero: numero,
                producto: lineas.count == 1 ? primera.nombre : "\(lineas.count) productos",
                cantidad: lineas.reduce(0) { $0 + $1.cantidad },
                costo: primera.costo,
                // Con varias líneas el IVA puede ser distinto en cada una; la
                // fila del listado muestra el de la primera, y el detalle las
                // tiene todas.
                iva: primera.iva,
                pago: credito ? "Crédito \(plazoDias) días" : "Contado",
                pagada: !credito,
                fecha: Formato.fechaDeHoy(),
                factura: comprobante)
        }
        guard !cuentaContableId.isEmpty else {
            throw ApiError.http(
                status: 400,
                mensaje: "Elegí la cuenta contable de la compra: tu ERP la necesita para asentarla.",
                ruta: "/compras")
        }
        guard credito || !cuentaPagoId.isEmpty else {
            throw ApiError.http(
                status: 400,
                mensaje: "Elegí la cuenta de pago: una compra al contado tiene que decir de dónde salió la plata.",
                ruta: "/compras")
        }

        let cuerpo: [String: Any] = [
            "proveedor_id": provId, "proveedor_nombre": provNombre,
            "origen_compra": "directa",
            // En dólares el ERP necesita las dos cosas: la moneda en la que se
            // pactó y a cuánto, porque los libros se llevan en guaraníes.
            "moneda": moneda, "tipo_cambio": moneda == "PYG" ? 1 : tipoCambio,
            "tipo_pago": credito ? "credito" : "contado",
            "plazo_dias": onull(credito ? plazoDias : nil),
            "cuotas": onull(credito ? cuotas : nil),
            "nro_timbrado": timbrado,
            "numero_comprobante": onull(comprobante),
            "tipo_comprobante": "Factura",
            "cuenta_contrapartida_id": credito ? NSNull() : onull(cuentaPagoId),
            "items": lineas.map { l in
                [
                    "producto_id": l.prodId, "producto_nombre": l.nombre,
                    "descripcion": l.nombre, "cantidad": l.cantidad,
                    "costo_unitario": l.costo, "iva_tipo": ivaDeCompra(l.iva),
                    "cuenta_contable_id": cuentaContableId,
                ]
            },
            "idempotency_key": UUID().uuidString,
        ]
        let r = try await ApiERP.post("/compras", cuerpo: cuerpo)
        guard let o = desenvolver(r) else {
            throw ApiError.http(status: 200, mensaje: "El ERP no devolvió la compra registrada.",
                                ruta: "/compras")
        }
        return aCompra(o)
    }

    /// En compras el ERP quiere el IVA como "10" / "5" / "exenta".
    private static func ivaDeCompra(_ i: Iva) -> String {
        switch i { case .diez: "10"; case .cinco: "5"; case .exenta: "exenta" }
    }

    /// Movimientos de stock reales, que antes eran sólo los de la sesión.
    static func movimientos(prodId: String? = nil) async throws -> [[String: Any]] {
        let crudo = try await ApiERP.crudo("/inventario/movimientos",
                                           query: ["producto_id": prodId])
        return try ApiERP.comoLista(crudo, clave: "movimientos", ruta: "/inventario/movimientos")
    }

    /// Registra la venta en el ERP. Devuelve el número que asignó el servidor.
    ///
    /// **El IVA va contenido en el precio**, que es como se factura en Paraguay:
    /// de ₲33.500 al 10% el impuesto son ₲3.045, no ₲3.350. Calcularlo por encima
    /// inflaría cada factura.
    ///
    /// Los totales van aparte de las líneas y son obligatorios: el ERP hace
    /// `Number(subtotal)` y si sale NaN corta con "Totales inválidos.". No son
    /// decorativos — son los que guarda, así que tienen que ser la suma exacta de
    /// las líneas o la venta queda con un total que no cierra.
    static func crearVenta(
        clienteId: String?,
        lineas: [(producto: InvProducto, cantidad: Double)],
        credito: Bool,
        plazoDias: Int,
        metodo: String,
        cliente: Cliente? = nil
    ) async throws -> String {
        if await !conErp() {
            return try await SupabaseDatos.crearVenta(
                clienteId: clienteId, cliente: cliente, lineas: lineas,
                credito: credito, plazoDias: plazoDias, metodo: metodo)
        }
        var items: [[String: Any]] = []
        var subtotal = 0, montoIva = 0, total = 0

        for l in lineas {
            let bruto = Int((Double(l.producto.precio) * l.cantidad).rounded())
            let r = tasa(l.producto.iva)
            let iva = Int((Double(bruto) * r / (1 + r)).rounded())
            items.append([
                "producto_id": l.producto.id,
                "producto_nombre": l.producto.nombre,
                "sku": l.producto.sku,
                "cantidad": l.cantidad,
                "precio_venta_original": l.producto.precio,
                "precio_venta": l.producto.precio,
                "tipo_iva": paraErp(l.producto.iva),
                "subtotal": bruto - iva,
                "monto_iva": iva,
                "total_linea": bruto,
            ])
            subtotal += bruto - iva; montoIva += iva; total += bruto
        }

        var cuerpo: [String: Any] = [
            "items": items,
            "subtotal": subtotal, "monto_iva": montoIva, "total": total,
            // El ERP llama GS a los guaraníes, la app PYG.
            "moneda": "GS",
            "tipo_venta": credito ? "CREDITO" : "CONTADO",
        ]
        if let clienteId { cuerpo["cliente_id"] = clienteId }
        if credito { cuerpo["plazo_dias"] = plazoDias } else { cuerpo["metodo_pago"] = metodo }

        let r = try await ApiERP.post("/ventas/create", cuerpo: cuerpo,
                                      idempotencia: UUID().uuidString)
        let o = (r as? [String: Any])?["data"] as? [String: Any] ?? (r as? [String: Any]) ?? [:]
        let v = (o["venta"] as? [String: Any]) ?? o
        return noVacio(v["numero_control"]) ?? noVacio(v["id"]) ?? "registrada"
    }

    static func tasa(_ i: Iva) -> Double {
        switch i { case .diez: 0.10; case .cinco: 0.05; case .exenta: 0 }
    }

    private static func paraErp(_ i: Iva) -> String {
        switch i { case .diez: "10%"; case .cinco: "5%"; case .exenta: "EXENTA" }
    }

    // MARK: mapeos

    private static func aProveedor(_ p: [String: Any]) -> Proveedor {
        let credito = (noVacio(p["condicion_pago"]) ?? "").lowercased().contains("credito")
        let cats = (p["categorias"] as? [[String: Any]])?.compactMap { noVacio($0["nombre"]) } ?? []
        return Proveedor(
            id: texto(p["id"]),
            nombre: primero(p["nombre"], p["nombre_comercial"], p["razon_social"]) ?? "Sin nombre",
            doc: noVacio(p["ruc"]) ?? "Sin documento",
            condicion: credito ? "Crédito \(texto(p["plazo_pago_dias"])) días" : "Contado",
            // Las categorías del ERP hacen de rubro. Si no tiene, no se inventa.
            rubro: cats.joined(separator: ", "),
            ciudad: noVacio(p["direccion"]) ?? "",
            contacto: noVacio(p["contacto"]) ?? "",
            tel: noVacio(p["telefono"]) ?? "",
            email: noVacio(p["email"]) ?? "",
            activo: (noVacio(p["estado"]) ?? "").lowercased() != "inactivo"
        )
    }

    private static func aCompra(_ c: [String: Any]) -> Compra {
        let credito = (noVacio(c["tipo_pago"]) ?? "").lowercased().contains("cred")
        let estado = (noVacio(c["estado"]) ?? "").lowercased()
        // El ERP manda una compra por producto, así que acá no hay líneas que
        // juntar: `total` cae a los campos sueltos y da lo mismo. Si algún día
        // las manda, se mapean acá y el resto ya funciona.
        return Compra(
            id: texto(c["id"]),
            numero: noVacio(c["numero_control"]) ?? String(texto(c["id"]).prefix(8)),
            provId: texto(c["proveedor_id"]),
            proveedor: noVacio(c["proveedor_nombre"]) ?? noVacio(c["proveedor"]) ?? "",
            producto: noVacio(c["producto_nombre"]) ?? "(sin nombre)",
            cantidad: numero(c["cantidad"]),
            costo: entero(c["costo_unitario"]),
            iva: Iva.desde(c["iva_tipo"]),
            pago: credito ? "Crédito" : "Contado",
            // Lo que el ERP no da por pagado queda pendiente: al revés se deja
            // de pagarle a un proveedor.
            pagada: ["pagad", "cerrad", "complet"].contains { estado.contains($0) },
            fecha: String((noVacio(c["fecha"]) ?? "").prefix(10)),
            factura: noVacio(c["numero_comprobante"]) ?? ""
        )
    }

    /// El sello del ERP, como fecha.
    ///
    /// Llega en ISO-8601, con o sin milésimas (`2026-11-02T09:03:48+00:00` o
    /// `...T09:03:48.123+00:00`). Son dos formatos distintos para
    /// `ISO8601DateFormatter`, así que se prueban los dos; los formateadores se
    /// guardan porque crearlos en cada fila de la lista cuesta más que parsear.
    private static let isoConMilesimas: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoSinMilesimas: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// Sin zona horaria no hay nada que deducir, así que se asume UTC: es lo que
    /// guarda la base y lo que mandan las rutas que sí la informan.
    private static let isoPelado: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f
    }()

    static func fecha(_ v: Any?) -> Date? {
        guard let s = noVacio(v) else { return nil }
        if let d = isoConMilesimas.date(from: s) { return d }
        if let d = isoSinMilesimas.date(from: s) { return d }
        return isoPelado.date(from: String(s.prefix(19)))
    }

    /// La hora de un mensaje, en la del teléfono.
    ///
    /// Antes esto era `suffix(14).prefix(5)` sobre el texto crudo. Andaba de
    /// casualidad con `2026-11-02T13:03:00+00:00` —25 caracteres justos— y se
    /// rompió el día que el ERP empezó a mandar milésimas: con
    /// `2026-11-02T09:03:48.123+00:00` esos mismos cortes caen sobre los
    /// MINUTOS y los SEGUNDOS, y el listado mostraba "3:48." en vez de "06:03".
    /// El punto del final era el de las milésimas.
    ///
    /// De paso arregla lo otro que hacía mal: cortar el texto muestra la hora
    /// del sello, que viene en UTC. Acá son tres horas menos.
    private static let soloHora: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_PY")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static func hora(_ v: Any?) -> String {
        guard let d = fecha(v) else { return "" }
        return soloHora.string(from: d)
    }

    /// Qué decir cuando un video llegó sin su archivo.
    ///
    /// Un video del canal QR entra en dos pasos: primero el mensaje, después los
    /// bytes, que el puente baja de WhatsApp y sube aparte. Entre un paso y el
    /// otro —y mientras el puente reintenta— el globo existe y el archivo no.
    /// Hasta acá eso decía "Video" y nada más, exactamente igual que cuando la
    /// descarga fracasó para siempre: dos finales opuestos con el mismo cartel,
    /// y el asesor sin saber si esperar o reclamar.
    ///
    /// Se distinguen por el reloj porque es lo único que hay: el puente no avisa
    /// cuando se rinde. Su cola de reintentos para un video llega a unos 23
    /// minutos, así que antes de 30 el archivo todavía puede aparecer y darlo
    /// por perdido sería mentir; pasados los 30 no viene más, y el único que
    /// puede arreglarlo es el cliente mandándolo de nuevo.
    static func avisoDeVideoFaltante(_ cuando: Date?) -> String {
        if let cuando, Date().timeIntervalSince(cuando) < 30 * 60 {
            return "El video se está descargando…"
        }
        return "El video no se pudo descargar. Pedile al cliente que lo mande de nuevo."
    }

    private static func aMensaje(_ m: [String: Any]) -> Mensaje? {
        let tipo = (noVacio(m["message_type"]) ?? "text").lowercased()
        let mio = (m["from_me"] as? Bool) ?? false
        let crudo = m["raw_payload"] as? [String: Any] ?? [:]

        var base = Mensaje(mio: mio, texto: "", hora: hora(m["created_at"]),
                           fecha: fecha(m["created_at"]), tick: "")
        base.wamid = wamidReal(m, crudo)
        base.id = identidad(m, base)
        if let c = cita(crudo) {
            base.citaTexto = c.texto
            base.citaMia = c.mio
            base.citaWamid = c.wamid
        }
        base.reenviado = (crudo["forwarded"] as? Bool)
            ?? ((crudo["context"] as? [String: Any])?["forwarded"] as? Bool) ?? false

        // Una reacción es un emoji sobre otro mensaje, no un mensaje.
        if tipo.contains("reaction") {
            let datos = (crudo["reaction"] as? [String: Any]) ?? (m["reaction"] as? [String: Any])
            let emoji = (noVacio(datos?["emoji"]) ?? noVacio(datos?["text"])
                         ?? noVacio(m["content"]) ?? "")
            // Un emoji vacío NO es un error: WhatsApp manda una reacción vacía
            // cuando alguien la quita. Lo que corresponde es no dibujar nada.
            if emoji.isEmpty { return nil }
            base.reaccion = emoji
            base.reaccionSobreMio = (datos?["sobreMio"] as? Bool) ?? mio
            return base
        }

        let contenido = noVacio(m["content"]) ?? ""
        let url = urlDeMedia(crudo) ?? urlEnTexto(contenido)
        let epigrafe = sinMarcador(
            noVacio((crudo["caption"]))
                ?? (url == nil ? contenido : pieDeContenido(contenido)))

        // "Eliminar para todos" no borra nada acá: WhatsApp avisa que el
        // mensaje se eliminó y el ERP lo guarda como una fila más, de tipo
        // `revoke`. Sin traducirlo el globo dice "[revoke]" crudo. Mismo texto
        // que usa el ERP en el inbox de escritorio.
        if tipo.contains("revoke")
            || contenido.trimmingCharacters(in: .whitespacesAndNewlines) == "[revoke]" {
            base.texto = "Se eliminó un mensaje"
        } else if tipo.contains("location") || contenido.trimmingCharacters(in: .whitespacesAndNewlines) == "[ubicación]" {
            // El texto guardado es el marcador "[ubicación]"; lo que importa
            // está en el sobre. Si el sobre no trae las coordenadas —puentes
            // viejos del QR— queda al menos una palabra legible en vez del
            // marcador con corchetes.
            base.ubicacion = UbicacionCompartida.delSobre(crudo)
            if base.ubicacion == nil { base.texto = "Ubicación" }
        } else if tipo.contains("sticker") {
            if let url { base.imagen = url; base.sticker = " " }
            else { base.sticker = contenido.count <= 4 && !contenido.isEmpty ? contenido : "" }
        } else if tipo.contains("image") {
            if let url { base.imagen = url; base.epigrafe = epigrafe }
            else { base.texto = epigrafe.isEmpty ? "Foto" : epigrafe }
        } else if tipo.contains("video") {
            if let url { base.video = url; base.epigrafe = epigrafe }
            else {
                let aviso = avisoDeVideoFaltante(base.fecha)
                base.texto = epigrafe.isEmpty ? aviso : epigrafe + "\n" + aviso
            }
        } else if tipo.contains("audio") || tipo.contains("voice") {
            if let url { base.audio = url } else { base.texto = "Audio" }
        } else if tipo.contains("document") {
            base.archivo = nombreDeArchivo(crudo)
            if let url {
                base.documento = url
                // El pie sólo si es un pie de verdad: si el ERP repitió ahí el
                // nombre del archivo, se dibujaría dos veces.
                base.epigrafe = epigrafe == base.archivo ? "" : epigrafe
            } else {
                base.texto = [base.archivo, epigrafe].first { !$0.isEmpty } ?? "Documento"
            }
        } else {
            base.texto = contenido
        }

        if mio {
            let estado = (noVacio(m["whatsapp_delivery_status"]) ?? "").lowercased()
            base.tick = estado.contains("read") ? "✓✓" : "✓"
        }
        return base
    }

    /// Lo que identifica a este mensaje entre dos lecturas.
    ///
    /// El `wamid` primero. Si no vino, el id de la fila en la base. Y si
    /// tampoco —no debería pasar—, lo que no cambia: de quién es, la hora, y
    /// el principio de lo que dice. Nunca algo al azar: un id al azar hace que
    /// el mensaje parezca otro cada vez que se lee.
    /// El id del mensaje **en WhatsApp**, que es el que hay que mandar para
    /// citarlo.
    ///
    /// No siempre es `wa_message_id`. Cuando el mensaje sale por YCloud, el
    /// proveedor contesta antes de tener el wamid y el ERP guarda ahí su id
    /// interno, que no es un id de WhatsApp. El wamid de verdad llega después,
    /// por el webhook de estado, y el ERP lo deja en `raw_payload.neura_wamid`.
    ///
    /// Citando con el id interno, WhatsApp dibuja la cita pero tocarla no
    /// lleva a ningún lado: ese id no corresponde a ningún mensaje en el
    /// teléfono del cliente. Era el "no me direcciona al audio".
    ///
    /// El del ERP primero, el otro de respaldo: los mensajes que entran y los
    /// que salen por el puente del QR traen el wamid bueno en `wa_message_id`.
    private static func wamidReal(_ m: [String: Any], _ crudo: [String: Any]) -> String {
        if let bueno = noVacio(crudo["neura_wamid"]) { return bueno }
        return noVacio(m["wa_message_id"]) ?? ""
    }

    private static func identidad(_ m: [String: Any], _ base: Mensaje) -> String {
        // La fila primero y el wamid después, al revés de como estaba. El
        // wamid de un mensaje que acabamos de mandar cambia cuando llega el
        // estado —del id interno al real—, y con él cambiaba la identidad del
        // globo: SwiftUI lo daba por otro mensaje y lo rehacía. La fila no
        // cambia nunca.
        if let fila = noVacio(m["id"]) { return "f:" + fila }
        if !base.wamid.isEmpty { return "w:" + base.wamid }
        let cuerpo = base.texto.isEmpty ? base.epigrafe : base.texto
        return "x:\(base.mio):\(base.hora):\(cuerpo.prefix(40))"
    }

    /// A qué mensaje responde éste. WhatsApp lo manda en el contexto del sobre.
    private static func cita(_ crudo: [String: Any]) -> (texto: String, mio: Bool, wamid: String)? {
        // `reply_context` es lo que guarda el ERP cuando la cita la hicimos
        // nosotros: ahí el texto ya viene resuelto. `context`/`quoted` es el
        // nodo de WhatsApp, que llega cuando cita el cliente.
        let ctx = (crudo["reply_context"] as? [String: Any])
            ?? (crudo["context"] as? [String: Any])
            ?? (crudo["quoted"] as? [String: Any])
        guard let ctx else { return nil }
        let crudoTexto = noVacio(ctx["preview"]) ?? noVacio(ctx["body"])
            ?? noVacio(ctx["text"]) ?? ""
        // En la cita el marcador sí se reemplaza por una palabra: ahí no hay
        // globo que dibuje el adjunto, y "Foto" dice lo que "[imagen]" quería
        // decir.
        let texto = sinMarcador(crudoTexto, paraCita: true)
        guard !texto.isEmpty else { return nil }
        return (texto, (ctx["from_me"] as? Bool) ?? false, wamidCitado(ctx))
    }

    /// El id del mensaje citado. Cada proveedor lo pone con otro nombre, y el
    /// puente del canal QR usa ids que no empiezan con `wamid.`, así que no se
    /// filtra por el prefijo: se toma el primero que venga.
    private static func wamidCitado(_ ctx: [String: Any]) -> String {
        for k in ["wa_message_id", "id", "message_id", "messageId", "wamid", "quoted_wamid"] {
            if let v = noVacio(ctx[k]) { return v }
        }
        return ""
    }

    private static func urlDeMedia(_ crudo: [String: Any]) -> String? {
        // 1) Lo que subimos nosotros. El ERP guarda el archivo en su storage y
        //    deja acá el enlace definitivo, que es el que conviene usar: no
        //    vence.
        if let erp = crudo["erp"] as? [String: Any], let u = enlace(erp["public_url"]) {
            return u
        }

        // 2) Lo que mandó el cliente. WhatsApp no lo pone arriba: viene adentro
        //    del sobre, bajo el tipo de adjunto, y puede estar anidado una o
        //    dos veces según de dónde llegó el mensaje. Sin mirar acá, el audio
        //    de un cliente quedaba como la palabra "Audio" mientras que el
        //    nuestro se escuchaba. Mismos lugares que mira el ERP.
        var sobres: [[String: Any]] = []
        for k in ["whatsappInboundMessage", "whatsappMessage"] {
            if let d = crudo[k] as? [String: Any] { sobres.append(d) }
        }
        sobres.append(crudo)

        for sobre in sobres {
            for tipo in ["image", "video", "audio", "document", "sticker"] {
                if let adjunto = sobre[tipo] as? [String: Any], let u = enlace(adjunto["link"]) {
                    return u
                }
            }
        }

        // 3) Las formas sueltas que ya veníamos aceptando.
        for k in ["media_url", "url", "link", "file_url"] {
            if let u = noVacio(crudo[k]) { return u }
        }
        if let a = crudo["media"] as? [String: Any] {
            for k in ["url", "link"] { if let u = noVacio(a[k]) { return u } }
        }
        return nil
    }

    /// Cómo se llama el archivo, mire donde mire el sobre.
    ///
    /// `erp.filename` es el que guardamos nosotros al subirlo; el de adentro
    /// del nodo `document` es el que mandó WhatsApp con el archivo del cliente.
    /// Mismos lugares que mira el ERP.
    private static func nombreDeArchivo(_ crudo: [String: Any]) -> String {
        if let erp = crudo["erp"] as? [String: Any], let n = noVacio(erp["filename"]) { return n }
        var sobres: [[String: Any]] = []
        for k in ["whatsappInboundMessage", "whatsappMessage"] {
            if let d = crudo[k] as? [String: Any] { sobres.append(d) }
        }
        sobres.append(crudo)
        for sobre in sobres {
            if let doc = sobre["document"] as? [String: Any], let n = noVacio(doc["filename"]) {
                return n
            }
        }
        return ""
    }

    /// El valor sólo si es una dirección http. Un `link` que no lo sea termina
    /// en un reproductor que nunca arranca.
    private static func enlace(_ v: Any?) -> String? {
        guard let s = noVacio(v) else { return nil }
        let b = s.lowercased()
        return b.hasPrefix("http://") || b.hasPrefix("https://") ? s : nil
    }

    /// Algunos sobres mandan la media como una URL suelta adentro del texto.
    private static func urlEnTexto(_ t: String) -> String? {
        guard let r = t.range(of: #"https?://\S+"#, options: .regularExpression) else { return nil }
        return String(t[r])
    }

    /// Borra la cuenta, si es nuestra.
    ///
    /// En una instalación sobre un ERP la cuenta es del ERP, no de la app: el
    /// vendedor que se da de baja de la app no puede perder el acceso al
    /// sistema de su empresa. Lo da de baja quien administra el ERP, y la app
    /// lo dice en vez de fingir que lo puede hacer.
    static func eliminarMiCuenta() async throws {
        if await conErp() {
            throw ApiError.http(
                status: 400,
                mensaje: "Tu cuenta es la del sistema de tu empresa, así que no se borra desde acá. Pedíselo a quien administra el ERP.",
                ruta: "/cuenta")
        }
        try await SupabaseDatos.eliminarMiCuenta()
    }

    private static func aChat(_ c: [String: Any]) -> Chat {
        let informaResp = c["agente_nombre"] != nil || c["cola_nombre"] != nil
        return Chat(
            id: texto(c["id"]),
            nombre: primero(c["contact_nombre"], c["contact_telefono"]) ?? "Sin nombre",
            hora: hora(c["last_message_at"]),
            noLeidos: cuantosSinLeer(c),
            vistaPrevia: vistaPrevia(noVacio(c["last_message_preview"]) ?? ""),
            responsable: primero(c["agente_nombre"], c["cola_nombre"]),
            informaResponsable: informaResp,
            cola: primero(c["cola_nombre"], c["queue_nombre"], c["cola"]) ?? "",
            // El ERP usa "closed"; se mira por prefijo para no atarse a esa
            // palabra exacta si otro ERP dice "cerrada".
            cerrada: ["clos", "cerr"].contains {
                texto(c["status"]).lowercased().hasPrefix($0)
            }
        )
    }

    /// Cuántos sin leer, mire donde mire el ERP.
    ///
    /// Cinco nombres distintos para el mismo número, y puede venir como texto:
    /// declararlo entero no impide que llegue `"3"`.
    private static func cuantosSinLeer(_ c: [String: Any]) -> Int {
        for k in ["unread_count", "unread", "unreadCount", "no_leidos", "mensajes_sin_leer"] {
            guard let v = c[k], !(v is NSNull) else { continue }
            if let n = v as? Int, n >= 0 { return n }
            if let d = v as? Double, d >= 0 { return Int(d) }
            if let t = v as? String, let n = Int(t.trimmingCharacters(in: .whitespaces)), n >= 0 {
                return n
            }
        }
        return 0
    }

    /// La vista previa de la lista, legible.
    ///
    /// Lo que el ERP guarda para un adjunto es un marcador: `[audio]`,
    /// `[documento] lista.pdf`. Sin traducirlo, el listado se lee como una
    /// columna de corchetes.
    ///
    /// Android le pone un emoji delante a cada uno. Acá no, por la regla de la
    /// app: los emojis son del contenido, no de la interfaz.
    static func vistaPrevia(_ crudo: String) -> String {
        guard let m = crudo.wholeMatch(of: /\s*\[(\w+)\]\s*(.*)/.dotMatchesNewlines())
        else { return crudo }
        let resto = String(m.2).trimmingCharacters(in: .whitespacesAndNewlines)
        if !resto.isEmpty { return resto }
        let nombres = [
            "imagen": "Foto", "image": "Foto",
            "video": "Video",
            "audio": "Audio", "voice": "Audio",
            "documento": "Documento", "document": "Documento",
            "sticker": "Sticker",
            "reaction": "Reaccionó",
            "revoke": "Mensaje eliminado",
        ]
        return nombres[String(m.1).lowercased()] ?? crudo
    }

    private static func aCliente(_ c: [String: Any]) -> Cliente {
        Cliente(
            id: texto(c["id"]),
            nombre: primero(c["nombre"], c["razon_social"], c["empresa"], c["nombre_contacto"])
                ?? "(sin nombre)",
            // `ruc_factura` es el que se usa para facturar; los otros son respaldo.
            doc: primero(c["ruc_factura"], c["ruc"], c["documento"]) ?? "",
            contacto: noVacio(c["nombre_contacto"]) ?? "",
            tel: primero(c["telefono"], c["telefono_secundario"]) ?? "",
            email: primero(c["email"], c["email_secundario"]) ?? "",
            zona: noVacio(c["ciudad"]) ?? "",
            direccion: noVacio(c["direccion"]) ?? "",
            lista: noVacio(c["tipo_cliente"]) ?? "Mayorista",
            // La baja operativa no borra la fila, pero el cliente deja de operar.
            activo: noVacio(c["baja_operativa_at"]) == nil
        )
    }

    private static func primero(_ vs: Any?...) -> String? {
        for v in vs { if let s = noVacio(v) { return s } }
        return nil
    }

    private static func aProducto(_ p: [String: Any]) -> InvProducto {
        InvProducto(
            id: texto(p["id"]),
            nombre: noVacio(p["nombre"]) ?? "(sin nombre)",
            sku: noVacio(p["sku"]) ?? "",
            barras: noVacio(p["codigo_barras"]) ?? "",
            unidad: noVacio(p["unidad_medida"]) ?? "UN",
            // Enteros: el guaraní no tiene centavos.
            costo: entero(p["costo_promedio"]),
            precio: entero(p["precio_venta"]),
            precioMayorista: p["precio_mayorista"].map { numero($0) }.flatMap {
                $0 > 0 ? Int($0.rounded()) : nil
            },
            iva: Iva.desde(p["tipo_iva"]),
            stock: numero(p["stock_actual"]),
            minimo: numero(p["stock_minimo"])
        )
    }

    private static func aVenta(_ v: [String: Any]) -> Venta {
        let fecha = String((noVacio(v["fecha"]) ?? noVacio(v["created_at"]) ?? "").prefix(10))
        let tipo = (noVacio(v["tipo_venta"]) ?? "").lowercased()
        let credito = tipo.contains("cred") || tipo.contains("cuota")

        // Los dos ERPs no devuelven lo mismo: uno manda `estado` en el listado y
        // el otro no lo selecciona. Sin este respaldo, con el segundo TODAS las
        // ventas se veían pendientes y el reporte mostraba cobranza cero.
        let estado = (noVacio(v["estado"]) ?? (credito ? "pendiente" : "completada")).lowercased()
        // Lo que el ERP no da por cerrado queda pendiente: una pendiente mostrada
        // como cobrada esconde plata sin cobrar.
        let cobrada = ["cobrad", "pagad", "cerrad", "complet"].contains { estado.contains($0) }

        let items = (v["items"] as? [[String: Any]]) ?? []
        return Venta(
            id: texto(v["id"]),
            iso: fecha,
            numero: noVacio(v["numero_control"]) ?? String(texto(v["id"]).prefix(8)),
            cliId: texto(v["cliente_id"]),
            cliente: noVacio(v["cliente_nombre"]) ?? "Sin nombre",
            doc: noVacio(v["cliente_doc"]) ?? "Sin documento",
            pago: credito
                ? "Crédito · \(v["plazo_dias"].map { "\($0)" } ?? "?") días"
                : "Contado · \(noVacio(v["metodo_pago"]) ?? "efectivo")",
            cobrada: cobrada,
            lineas: items.map { l in
                VentaLinea(
                    // El nombre va copiado en la línea: una factura vieja sigue
                    // diciendo lo que decía aunque le cambien el nombre al producto.
                    nombre: noVacio(l["producto_nombre"]) ?? noVacio(l["sku"]) ?? "(sin nombre)",
                    qty: numero(l["cantidad_total_base"] ?? l["cantidad"]),
                    precio: entero(l["precio_venta"]),
                    iva: Iva.desde(l["tipo_iva"])
                )
            }
        )
    }

    // MARK: lectura tolerante
    // El ERP manda números como number o como string según el endpoint.

    private static func texto(_ v: Any?) -> String {
        guard let v, !(v is NSNull) else { return "" }
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return String(describing: v)
    }

    private static func noVacio(_ v: Any?) -> String? {
        let s = texto(v).trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }

    private static func numero(_ v: Any?) -> Double {
        if let d = v as? Double { return d }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) ?? 0 }
        return 0
    }

    private static func entero(_ v: Any?) -> Int {
        Int(numero(v).rounded())
    }
}
