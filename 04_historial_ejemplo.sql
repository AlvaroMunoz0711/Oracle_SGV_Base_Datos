-- =========================================================
-- SGV - BLOQUE 4: CLIENTES Y HISTORIAL DE EJEMPLO
--
-- Llena las tablas que faltan para tener un sistema "vivo":
--   CLIENTES, CAJAS, VENTAS, DETALLES_VENTA, PAGOS, FACTURAS,
--   DEVOLUCIONES, DETALLES_DEVOLUCION, MOVIMIENTOS_INVENTARIO
--   y AUDITORIA.
--
-- Ejecutar DESPUES de:
--   1) procedimientos.sql
--   2) bloque2_datos_y_plsql.sql
--   3) python -m services.crear_usuarios_iniciales
--   4) bloque3_productos_ejemplo.sql
--
-- Genera 14 dias de historial (hasta ayer): una caja cerrada por
-- dia, unas 5 a 8 ventas por caja con factura y pagos, algunas
-- facturas anuladas, 2 devoluciones y movimientos de inventario
-- (compras, perdida, ajuste). Los datos son ficticios.
--
-- Si ya existen ventas NO genera el historial otra vez (los
-- clientes si se completan sin duplicar). Al final del archivo hay
-- un bloque comentado para borrar el historial de ejemplo antes de
-- empezar a vender de verdad.
-- =========================================================

SET SERVEROUTPUT ON

-- =========================================================
-- 1. CLIENTES (se identifican por tipo + numero de documento)
-- =========================================================

INSERT INTO CLIENTES (
    TIPO_DOCUMENTO, NUMERO_DOCUMENTO, NOMBRE_COMPLETO,
    TELEFONO, CORREO, DIRECCION, ESTADO
)
SELECT c.td, c.nd, c.nom, c.tel, c.mail, c.dir, c.est
FROM (
    SELECT 'CC' td, '1020304050' nd, 'Laura Camila Rodriguez Pardo' nom, '3001234567' tel, 'laura.rodriguez@example.com' mail, 'Cra 15 # 80-20, Bogota' dir, 'A' est FROM DUAL UNION ALL
    SELECT 'CC', '79854321', 'Carlos Andres Gomez Rios', '3109876543', 'carlos.gomez@example.com', 'Calle 45 # 12-30, Medellin', 'A' FROM DUAL UNION ALL
    SELECT 'CC', '52123987', 'Marta Lucia Torres Vega', '3152223344', 'marta.torres@example.com', 'Av 6N # 23-10, Cali', 'A' FROM DUAL UNION ALL
    SELECT 'CC', '1098765432', 'Juan Sebastian Herrera', '3205558899', 'juan.herrera@example.com', 'Cra 27 # 36-14, Bucaramanga', 'A' FROM DUAL UNION ALL
    SELECT 'CC', '80123456', 'Diego Fernando Castro', '3016667788', NULL, 'Calle 100 # 19-61, Bogota', 'A' FROM DUAL UNION ALL
    SELECT 'CC', '1015432109', 'Paola Andrea Mejia', '3178889900', 'paola.mejia@example.com', NULL, 'A' FROM DUAL UNION ALL
    SELECT 'CC', '43876210', 'Luz Marina Ospina', '3043332211', NULL, 'Cra 50 # 10-05, Medellin', 'A' FROM DUAL UNION ALL
    SELECT 'CC', '71654890', 'Hernan Dario Salazar', '3124445566', 'hernan.salazar@example.com', 'Calle 8 # 4-22, Pereira', 'A' FROM DUAL UNION ALL
    SELECT 'CE', '456789', 'Maria Alejandra Fuentes', '3187776655', 'm.fuentes@example.com', 'Cra 7 # 71-21, Bogota', 'A' FROM DUAL UNION ALL
    SELECT 'CC', '1032456789', 'Santiago Alvarez Ruiz', '3229990011', 'santiago.alvarez@example.com', 'Calle 72 # 10-07, Bogota', 'A' FROM DUAL UNION ALL
    SELECT 'NIT', '900123456-7', 'Ferreteria El Constructor S.A.S.', '6012345678', 'compras@elconstructor.example.com', 'Zona Industrial Calle 13 # 38-50, Bogota', 'A' FROM DUAL UNION ALL
    SELECT 'NIT', '901234567-8', 'Papeleria Escolar Los Andes Ltda.', '6045551234', 'ventas@losandes.example.com', 'Cra 43A # 1-50, Medellin', 'A' FROM DUAL UNION ALL
    SELECT 'CC', '1110223344', 'Valentina Ortiz Londono', '3112220099', 'valentina.ortiz@example.com', 'Cra 9 # 15-30, Ibague', 'A' FROM DUAL UNION ALL
    SELECT 'CC', '16789012', 'Jorge Eliecer Martinez', '3165554433', NULL, 'Calle 20 # 5-18, Cali', 'A' FROM DUAL UNION ALL
    SELECT 'CC', '39555123', 'Beatriz Elena Cano', '3004443322', 'beatriz.cano@example.com', 'Cra 70 # 44-12, Medellin', 'I' FROM DUAL
) c
WHERE NOT EXISTS (
    SELECT 1 FROM CLIENTES x
    WHERE x.TIPO_DOCUMENTO = c.td AND x.NUMERO_DOCUMENTO = c.nd
);

COMMIT;


-- =========================================================
-- 2. HISTORIAL: CAJAS, VENTAS, FACTURAS, PAGOS, DEVOLUCIONES,
--    MOVIMIENTOS Y AUDITORIA (una sola transaccion)
-- =========================================================

DECLARE
    TYPE t_det  IS RECORD (
        id NUMBER, cant NUMBER, precio NUMBER, costo NUMBER,
        iva NUMBER, sub NUMBER, imp NUMBER, tot NUMBER
    );
    TYPE t_dets IS TABLE OF t_det INDEX BY PLS_INTEGER;

    v_admin   NUMBER;
    v_cajero  NUMBER;
    v_cf      NUMBER;
    v_n       NUMBER;
    v_user    NUMBER;
    v_dia     DATE;
    v_caja    NUMBER;
    v_inicial NUMBER;
    v_nventas NUMBER;
    v_cli     NUMBER;
    v_venta   NUMBER;
    v_primera NUMBER;
    v_ultima  NUMBER;
    v_fac     NUMBER;
    v_tv      NUMBER;
    v_te      NUMBER;
    v_tt      NUMBER;
    v_tr      NUMBER;
    v_esp     NUMBER;
    v_cont    NUMBER;
    v_obs     VARCHAR2(100);
    c_ventas  NUMBER := 0;
    c_anul    NUMBER := 0;
    c_dev     NUMBER := 0;

    -- Movimiento de inventario con su actualizacion de stock
    PROCEDURE mov (
        p_prod NUMBER, p_tipo VARCHAR2, p_motivo VARCHAR2, p_cant NUMBER,
        p_fecha DATE, p_user NUMBER, p_obs VARCHAR2,
        p_venta NUMBER DEFAULT NULL, p_dev NUMBER DEFAULT NULL
    ) IS
        v_ant NUMBER;
        v_new NUMBER;
    BEGIN
        SELECT STOCK_ACTUAL INTO v_ant
        FROM PRODUCTOS WHERE ID_PRODUCTO = p_prod FOR UPDATE;

        v_new := CASE WHEN p_tipo = 'ENTRADA'
                      THEN v_ant + p_cant ELSE v_ant - p_cant END;

        IF v_new < 0 THEN
            RETURN;
        END IF;

        UPDATE PRODUCTOS SET STOCK_ACTUAL = v_new
        WHERE ID_PRODUCTO = p_prod;

        INSERT INTO MOVIMIENTOS_INVENTARIO (
            ID_PRODUCTO, ID_USUARIO, ID_VENTA, ID_DEVOLUCION,
            TIPO_MOVIMIENTO, MOTIVO, CANTIDAD, STOCK_ANTERIOR,
            STOCK_NUEVO, FECHA_MOVIMIENTO, OBSERVACIONES
        )
        VALUES (
            p_prod, p_user, p_venta, p_dev,
            p_tipo, p_motivo, p_cant, v_ant,
            v_new, p_fecha, p_obs
        );
    END mov;

    -- Crea una venta completa (detalles, pagos, factura, auditoria).
    -- Solo vende lo que supera el stock minimo, para conservar las
    -- alertas de stock bajo del catalogo de ejemplo.
    FUNCTION vender (
        p_fecha DATE, p_cliente NUMBER, p_user NUMBER,
        p_caja NUMBER, p_lineas NUMBER
    ) RETURN NUMBER IS
        v_d     t_dets;
        v_k     PLS_INTEGER := 0;
        v_try   PLS_INTEGER := 0;
        v_dup   BOOLEAN;
        v_id    NUMBER;
        v_pv    NUMBER;
        v_pc    NUMBER;
        v_iva   NUMBER;
        v_stock NUMBER;
        v_min   NUMBER;
        v_cant  NUMBER;
        v_sub   NUMBER := 0;
        v_imp   NUMBER := 0;
        v_tot   NUMBER;
        v_vta   NUMBER;
        v_r     NUMBER;
        v_ef    NUMBER;

        PROCEDURE pago (p_metodo VARCHAR2, p_valor NUMBER, p_ref VARCHAR2) IS
        BEGIN
            INSERT INTO PAGOS (
                ID_VENTA, METODO_PAGO, VALOR, REFERENCIA, FECHA_PAGO, ESTADO
            )
            VALUES (v_vta, p_metodo, p_valor, p_ref, p_fecha, 'CONFIRMADO');
        END pago;
    BEGIN
        WHILE v_k < p_lineas AND v_try < 12 LOOP
            v_try := v_try + 1;

            BEGIN
                SELECT ID_PRODUCTO, PRECIO_VENTA, PRECIO_COMPRA,
                       IMPUESTO_PCT, STOCK_ACTUAL, STOCK_MINIMO
                INTO v_id, v_pv, v_pc, v_iva, v_stock, v_min
                FROM (
                    SELECT ID_PRODUCTO, PRECIO_VENTA, PRECIO_COMPRA,
                           IMPUESTO_PCT, STOCK_ACTUAL, STOCK_MINIMO
                    FROM PRODUCTOS
                    WHERE ESTADO = 'A' AND STOCK_ACTUAL - STOCK_MINIMO >= 1
                    ORDER BY DBMS_RANDOM.VALUE
                )
                WHERE ROWNUM = 1;
            EXCEPTION
                WHEN NO_DATA_FOUND THEN EXIT;
            END;

            v_dup := FALSE;
            FOR i IN 1 .. v_k LOOP
                IF v_d(i).id = v_id THEN
                    v_dup := TRUE;
                END IF;
            END LOOP;

            IF NOT v_dup THEN
                v_cant := LEAST(TRUNC(DBMS_RANDOM.VALUE(1, 4)), v_stock - v_min);
                v_k := v_k + 1;
                v_d(v_k).id     := v_id;
                v_d(v_k).cant   := v_cant;
                v_d(v_k).precio := v_pv;
                v_d(v_k).costo  := v_pc;
                v_d(v_k).iva    := v_iva;
                v_d(v_k).sub    := ROUND(v_cant * v_pv, 2);
                v_d(v_k).imp    := ROUND(v_d(v_k).sub * v_iva / 100, 2);
                v_d(v_k).tot    := v_d(v_k).sub + v_d(v_k).imp;
                v_sub := v_sub + v_d(v_k).sub;
                v_imp := v_imp + v_d(v_k).imp;
            END IF;
        END LOOP;

        IF v_k = 0 THEN
            RETURN NULL;
        END IF;

        v_tot := v_sub + v_imp;

        INSERT INTO VENTAS (
            ID_CLIENTE, ID_USUARIO, ID_CAJA, FECHA_VENTA,
            SUBTOTAL, DESCUENTO, IMPUESTO, TOTAL, ESTADO
        )
        VALUES (
            p_cliente, p_user, p_caja, p_fecha,
            v_sub, 0, v_imp, v_tot, 'CONFIRMADA'
        )
        RETURNING ID_VENTA INTO v_vta;

        FOR i IN 1 .. v_k LOOP
            INSERT INTO DETALLES_VENTA (
                ID_VENTA, ID_PRODUCTO, CANTIDAD, PRECIO_UNITARIO,
                COSTO_UNITARIO, IMPUESTO_PCT, SUBTOTAL, IMPUESTO, TOTAL
            )
            VALUES (
                v_vta, v_d(i).id, v_d(i).cant, v_d(i).precio,
                v_d(i).costo, v_d(i).iva, v_d(i).sub, v_d(i).imp, v_d(i).tot
            );

            mov(v_d(i).id, 'SALIDA', 'VENTA', v_d(i).cant, p_fecha,
                p_user, NULL, v_vta);
        END LOOP;

        -- Forma de pago: 55% efectivo, 25% tarjeta, 13% transferencia,
        -- 7% mixto (mitad efectivo, resto tarjeta)
        v_r := DBMS_RANDOM.VALUE(0, 1);

        IF v_r < 0.55 THEN
            pago('EFECTIVO', v_tot, NULL);
        ELSIF v_r < 0.80 THEN
            pago('TARJETA', v_tot,
                 'AUT-' || LPAD(TRUNC(DBMS_RANDOM.VALUE(1, 999999)), 6, '0'));
        ELSIF v_r < 0.93 THEN
            pago('TRANSFERENCIA', v_tot,
                 'TRF-' || LPAD(TRUNC(DBMS_RANDOM.VALUE(1, 999999)), 6, '0'));
        ELSE
            v_ef := ROUND(v_tot / 2, 2);
            pago('EFECTIVO', v_ef, NULL);
            pago('TARJETA', v_tot - v_ef,
                 'AUT-' || LPAD(TRUNC(DBMS_RANDOM.VALUE(1, 999999)), 6, '0'));
        END IF;

        INSERT INTO FACTURAS (
            ID_VENTA, NUMERO_FACTURA, FECHA_EMISION, ESTADO
        )
        VALUES (
            v_vta, 'SGV-' || LPAD(v_vta, 8, '0'), p_fecha, 'EMITIDA'
        );

        INSERT INTO AUDITORIA (
            ID_USUARIO, ACCION, TABLA_AFECTADA, ID_REGISTRO,
            FECHA_EVENTO, DETALLE
        )
        VALUES (
            p_user, 'VENTA_REALIZADA', 'VENTAS', v_vta,
            CAST(p_fecha AS TIMESTAMP),
            'Venta ' || v_vta || ' confirmada. Total: $' || v_tot
            || '. Comprobante: SGV-' || LPAD(v_vta, 8, '0')
        );

        RETURN v_vta;
    END vender;

    -- Devuelve 1 unidad del primer producto de una venta
    PROCEDURE devolver (p_venta NUMBER, p_user NUMBER) IS
        v_det   NUMBER;
        v_prod  NUMBER;
        v_precio NUMBER;
        v_f     DATE;
        v_dev   NUMBER;
    BEGIN
        SELECT ID_DETALLE, ID_PRODUCTO, PRECIO_UNITARIO, FECHA_VENTA
        INTO v_det, v_prod, v_precio, v_f
        FROM (
            SELECT D.ID_DETALLE, D.ID_PRODUCTO, D.PRECIO_UNITARIO, V.FECHA_VENTA
            FROM DETALLES_VENTA D
            INNER JOIN VENTAS V ON V.ID_VENTA = D.ID_VENTA
            WHERE D.ID_VENTA = p_venta
            ORDER BY D.ID_DETALLE
        )
        WHERE ROWNUM = 1;

        INSERT INTO DEVOLUCIONES (
            ID_VENTA, ID_USUARIO, FECHA_DEVOLUCION, MOTIVO,
            TOTAL_DEVOLUCION, ESTADO
        )
        VALUES (
            p_venta, p_user, v_f + 1/24, 'Producto con defecto de fabrica',
            v_precio, 'REGISTRADA'
        )
        RETURNING ID_DEVOLUCION INTO v_dev;

        INSERT INTO DETALLES_DEVOLUCION (
            ID_DEVOLUCION, ID_DETALLE_VENTA, ID_PRODUCTO, CANTIDAD,
            PRECIO_UNITARIO, SUBTOTAL
        )
        VALUES (v_dev, v_det, v_prod, 1, v_precio, v_precio);

        mov(v_prod, 'ENTRADA', 'DEVOLUCION', 1, v_f + 1/24, p_user,
            'Devolucion ' || v_dev || ' de la venta ' || p_venta,
            p_venta, v_dev);
    END devolver;
BEGIN
    DBMS_RANDOM.SEED(2026);   -- mismos datos cada vez que se ejecute

    -- ---------- comprobaciones previas ----------
    SELECT COUNT(*) INTO v_n FROM VENTAS;
    IF v_n > 0 THEN
        DBMS_OUTPUT.PUT_LINE(
            'Ya existen ventas: no se genera el historial. '
            || 'Usa el bloque de borrado al final del archivo si quieres repetirlo.');
        RETURN;
    END IF;

    SELECT COUNT(*) INTO v_n FROM PRODUCTOS WHERE ESTADO = 'A';
    IF v_n < 10 THEN
        RAISE_APPLICATION_ERROR(-20020,
            'Faltan productos: ejecuta antes bloque3_productos_ejemplo.sql');
    END IF;

    SELECT COUNT(*) INTO v_n FROM USER_OBJECTS
    WHERE OBJECT_NAME = 'SP_ANULAR_FACTURA' AND STATUS = 'VALID';
    IF v_n = 0 THEN
        RAISE_APPLICATION_ERROR(-20021,
            'Falta SP_ANULAR_FACTURA valido: ejecuta bloque2_datos_y_plsql.sql');
    END IF;

    SELECT MIN(U.ID_USUARIO) INTO v_admin
    FROM USUARIOS U INNER JOIN ROLES R ON R.ID_ROL = U.ID_ROL
    WHERE R.NOMBRE = 'ADMINISTRADOR' AND U.ESTADO = 'A';

    SELECT MIN(U.ID_USUARIO) INTO v_cajero
    FROM USUARIOS U INNER JOIN ROLES R ON R.ID_ROL = U.ID_ROL
    WHERE R.NOMBRE = 'CAJERO' AND U.ESTADO = 'A';

    IF v_admin IS NULL THEN
        RAISE_APPLICATION_ERROR(-20022,
            'Crea primero los usuarios: python -m services.crear_usuarios_iniciales');
    END IF;

    v_cajero := NVL(v_cajero, v_admin);

    SELECT MIN(ID_CLIENTE) INTO v_cf
    FROM CLIENTES WHERE NUMERO_DOCUMENTO = '222222222222';

    IF v_cf IS NULL THEN
        RAISE_APPLICATION_ERROR(-20023,
            'Falta el cliente Consumidor Final (bloque2_datos_y_plsql.sql)');
    END IF;

    SELECT COUNT(*) INTO v_n FROM CAJAS
    WHERE ESTADO = 'ABIERTA' AND ID_USUARIO_APERTURA IN (v_admin, v_cajero);
    IF v_n > 0 THEN
        RAISE_APPLICATION_ERROR(-20024,
            'Hay una caja abierta del administrador o cajero: cierrala desde la app y repite.');
    END IF;

    -- ---------- 14 dias de historial, del mas antiguo a ayer ----------
    FOR d IN REVERSE 1 .. 14 LOOP
        v_dia := TRUNC(SYSDATE) - d;
        v_user := CASE WHEN MOD(d, 4) = 0 THEN v_admin ELSE v_cajero END;
        v_primera := NULL;
        v_ultima  := NULL;

        -- Movimientos de inventario "de bodega" (antes de abrir caja)
        IF d = 10 THEN   -- compra a proveedor de 5 productos
            FOR r IN (
                SELECT ID_PRODUCTO FROM (
                    SELECT ID_PRODUCTO FROM PRODUCTOS
                    WHERE STOCK_ACTUAL > STOCK_MINIMO
                    ORDER BY DBMS_RANDOM.VALUE
                ) WHERE ROWNUM <= 5
            ) LOOP
                mov(r.ID_PRODUCTO, 'ENTRADA', 'COMPRA', 40,
                    v_dia + 7/24, v_admin, 'Compra a proveedor');
            END LOOP;
        ELSIF d = 6 THEN -- perdida de mercancia
            FOR r IN (
                SELECT ID_PRODUCTO FROM (
                    SELECT ID_PRODUCTO FROM PRODUCTOS
                    WHERE STOCK_ACTUAL - STOCK_MINIMO >= 3
                    ORDER BY DBMS_RANDOM.VALUE
                ) WHERE ROWNUM <= 1
            ) LOOP
                mov(r.ID_PRODUCTO, 'SALIDA', 'PERDIDA', 2,
                    v_dia + 7/24, v_admin, 'Producto danado en bodega');
            END LOOP;
        ELSIF d = 4 THEN -- ajuste por conteo fisico
            FOR r IN (
                SELECT ID_PRODUCTO FROM (
                    SELECT ID_PRODUCTO FROM PRODUCTOS
                    WHERE STOCK_ACTUAL - STOCK_MINIMO >= 2
                    ORDER BY DBMS_RANDOM.VALUE
                ) WHERE ROWNUM <= 1
            ) LOOP
                mov(r.ID_PRODUCTO, 'SALIDA', 'AJUSTE', 1,
                    v_dia + 7/24, v_admin, 'Ajuste por conteo fisico');
            END LOOP;
        END IF;

        -- Apertura de caja
        v_inicial := TRUNC(DBMS_RANDOM.VALUE(1, 4)) * 50000;

        INSERT INTO CAJAS (
            ID_USUARIO_APERTURA, FECHA_APERTURA, MONTO_INICIAL, ESTADO
        )
        VALUES (v_user, v_dia + 8/24, v_inicial, 'ABIERTA')
        RETURNING ID_CAJA INTO v_caja;

        -- Ventas del dia
        v_nventas := TRUNC(DBMS_RANDOM.VALUE(5, 9));

        FOR i IN 1 .. v_nventas LOOP
            IF DBMS_RANDOM.VALUE(0, 1) < 0.4 THEN
                v_cli := v_cf;
            ELSE
                SELECT ID_CLIENTE INTO v_cli FROM (
                    SELECT ID_CLIENTE FROM CLIENTES
                    WHERE ESTADO = 'A' ORDER BY DBMS_RANDOM.VALUE
                ) WHERE ROWNUM = 1;
            END IF;

            v_venta := vender(
                v_dia + 9/24 + (i * 60 + TRUNC(DBMS_RANDOM.VALUE(0, 40))) / 1440,
                v_cli, v_user, v_caja, TRUNC(DBMS_RANDOM.VALUE(1, 5))
            );

            IF v_venta IS NOT NULL THEN
                c_ventas := c_ventas + 1;
                IF v_primera IS NULL THEN
                    v_primera := v_venta;
                END IF;
                v_ultima := v_venta;
            END IF;
        END LOOP;

        -- Cada 5 dias se anula la ultima factura del dia
        -- (usa el procedimiento real SP_ANULAR_FACTURA)
        IF MOD(d, 5) = 0 AND v_ultima IS NOT NULL AND v_ultima <> v_primera THEN
            SELECT ID_FACTURA INTO v_fac FROM FACTURAS WHERE ID_VENTA = v_ultima;

            SP_ANULAR_FACTURA(
                v_fac, v_admin, 'Error en el cobro, se anula y se factura de nuevo'
            );

            UPDATE MOVIMIENTOS_INVENTARIO
            SET FECHA_MOVIMIENTO = (SELECT FECHA_VENTA FROM VENTAS
                                    WHERE ID_VENTA = v_ultima) + 10/1440
            WHERE ID_VENTA = v_ultima AND MOTIVO = 'ANULACION';

            c_anul := c_anul + 1;
        END IF;

        -- Dos devoluciones en dias concretos
        IF d IN (9, 3) AND v_primera IS NOT NULL THEN
            devolver(v_primera, v_admin);
            c_dev := c_dev + 1;
        END IF;

        -- Cierre de caja (mismos calculos que services/caja.py)
        SELECT NVL(SUM(TOTAL), 0) INTO v_tv
        FROM VENTAS WHERE ID_CAJA = v_caja AND ESTADO = 'CONFIRMADA';

        SELECT NVL(SUM(CASE WHEN P.METODO_PAGO = 'EFECTIVO' THEN P.VALOR END), 0),
               NVL(SUM(CASE WHEN P.METODO_PAGO = 'TARJETA' THEN P.VALOR END), 0),
               NVL(SUM(CASE WHEN P.METODO_PAGO = 'TRANSFERENCIA' THEN P.VALOR END), 0)
        INTO v_te, v_tt, v_tr
        FROM PAGOS P INNER JOIN VENTAS V ON V.ID_VENTA = P.ID_VENTA
        WHERE V.ID_CAJA = v_caja AND V.ESTADO = 'CONFIRMADA'
          AND P.ESTADO = 'CONFIRMADO';

        v_esp := v_inicial + v_te;

        IF MOD(d, 7) = 0 THEN
            v_cont := v_esp - 2000;
            v_obs := 'Faltante de $2000 al contar';
        ELSIF MOD(d, 7) = 3 THEN
            v_cont := v_esp + 1000;
            v_obs := 'Sobrante de $1000 al contar';
        ELSE
            v_cont := v_esp;
            v_obs := 'Cierre sin novedad';
        END IF;

        UPDATE CAJAS
        SET ID_USUARIO_CIERRE = v_user,
            FECHA_CIERRE = v_dia + 19/24,
            TOTAL_VENTAS = v_tv,
            TOTAL_EFECTIVO = v_te,
            TOTAL_TARJETA = v_tt,
            TOTAL_TRANSFERENCIA = v_tr,
            TOTAL_ESPERADO = v_esp,
            TOTAL_CONTADO = v_cont,
            DIFERENCIA = v_cont - v_esp,
            ESTADO = 'CERRADA',
            OBSERVACIONES = v_obs
        WHERE ID_CAJA = v_caja;
    END LOOP;

    COMMIT;

    DBMS_OUTPUT.PUT_LINE('Historial generado: ' || c_ventas || ' ventas, '
        || c_anul || ' facturas anuladas, ' || c_dev || ' devoluciones.');
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK;
        RAISE;
END;
/

-- Verificacion rapida:
--   SELECT ESTADO, COUNT(*) FROM VENTAS GROUP BY ESTADO;
--   SELECT ID_CAJA, FECHA_APERTURA, TOTAL_VENTAS, DIFERENCIA, ESTADO FROM CAJAS ORDER BY 1;
--   SELECT COUNT(*) FROM FACTURAS;   -- igual que el numero de ventas
--   SELECT NOMBRE, STOCK_ACTUAL, STOCK_MINIMO FROM V_PRODUCTOS_STOCK_BAJO;  -- 3 productos


-- =========================================================
-- BORRAR EL HISTORIAL DE EJEMPLO (antes de usar el sistema "en serio")
-- Quita los marcadores de comentario que rodean los DELETE y ejecuta. Deja intactos usuarios,
-- productos, categorias y clientes. OJO: el stock de los productos
-- queda como esta; ajustalo despues desde Inventario.
-- =========================================================
/*
DELETE FROM DETALLES_DEVOLUCION;
DELETE FROM MOVIMIENTOS_INVENTARIO WHERE ID_VENTA IS NOT NULL OR ID_DEVOLUCION IS NOT NULL;
DELETE FROM DEVOLUCIONES;
DELETE FROM PAGOS;
DELETE FROM FACTURAS;
DELETE FROM DETALLES_VENTA;
DELETE FROM VENTAS;
DELETE FROM CAJAS;
DELETE FROM AUDITORIA WHERE ACCION = 'VENTA_REALIZADA';
COMMIT;
*/
