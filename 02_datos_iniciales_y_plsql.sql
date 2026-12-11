-- =========================================================
-- SISTEMA DE GESTION DE VENTAS (SGV)
-- Base de datos: Oracle XE      Esquema: SGV_APP
-- BLOQUE 2: DATOS INICIALES Y PL/SQL
--
-- Ejecutar DESPUES de procedimientos.sql (bloque 1),
-- conectado como SGV_APP, con "Ejecutar script" (F5)
-- en SQL Developer.
-- =========================================================


-- =========================================================
-- 1. DATOS INICIALES
-- =========================================================

-- Roles del sistema (RF02 / seccion 2 del documento)
INSERT INTO ROLES (NOMBRE, DESCRIPCION)
SELECT 'ADMINISTRADOR', 'Acceso total al sistema'
FROM DUAL
WHERE NOT EXISTS (SELECT 1 FROM ROLES WHERE NOMBRE = 'ADMINISTRADOR');

INSERT INTO ROLES (NOMBRE, DESCRIPCION)
SELECT 'CAJERO', 'Registra ventas y administra su caja'
FROM DUAL
WHERE NOT EXISTS (SELECT 1 FROM ROLES WHERE NOMBRE = 'CAJERO');

INSERT INTO ROLES (NOMBRE, DESCRIPCION)
SELECT 'SUPERVISOR', 'Consulta reportes, ventas e inventario'
FROM DUAL
WHERE NOT EXISTS (SELECT 1 FROM ROLES WHERE NOMBRE = 'SUPERVISOR');

-- Categoria por defecto
INSERT INTO CATEGORIAS (NOMBRE, DESCRIPCION)
SELECT 'General', 'Categoria por defecto'
FROM DUAL
WHERE NOT EXISTS (SELECT 1 FROM CATEGORIAS WHERE NOMBRE = 'General');

-- Cliente obligatorio "Consumidor Final" (RF03)
INSERT INTO CLIENTES (TIPO_DOCUMENTO, NUMERO_DOCUMENTO, NOMBRE_COMPLETO)
SELECT 'CC', '222222222222', 'Consumidor Final'
FROM DUAL
WHERE NOT EXISTS (
    SELECT 1 FROM CLIENTES WHERE NUMERO_DOCUMENTO = '222222222222'
);

COMMIT;


-- =========================================================
-- 2. VISTA: PRODUCTOS CON STOCK BAJO (RF06)
--    stock_actual <= stock_minimo
-- =========================================================

CREATE OR REPLACE VIEW V_PRODUCTOS_STOCK_BAJO AS
SELECT
    P.ID_PRODUCTO,
    P.CODIGO,
    P.NOMBRE,
    P.STOCK_ACTUAL,
    P.STOCK_MINIMO
FROM PRODUCTOS P
WHERE P.ESTADO = 'A'
  AND P.STOCK_ACTUAL <= P.STOCK_MINIMO;
/


-- =========================================================
-- 3. FUNCION: TOTAL VENDIDO EN UN DIA
-- =========================================================

CREATE OR REPLACE FUNCTION FN_TOTAL_VENTAS_DIA (
    p_fecha IN DATE
) RETURN NUMBER
IS
    v_total NUMBER;
BEGIN
    SELECT NVL(SUM(TOTAL), 0)
    INTO v_total
    FROM VENTAS
    WHERE ESTADO = 'CONFIRMADA'
      AND FECHA_VENTA >= TRUNC(p_fecha)
      AND FECHA_VENTA <  TRUNC(p_fecha) + 1;

    RETURN v_total;
END FN_TOTAL_VENTAS_DIA;
/


-- =========================================================
-- 4. TRIGGER: AUDITORIA DE CAMBIOS DE INVENTARIO (RF16)
--    Cada movimiento de inventario deja una fila en AUDITORIA,
--    salvo las ventas (ya se auditan como VENTA_REALIZADA) y las
--    anulaciones (las audita SP_ANULAR_FACTURA).
-- =========================================================

CREATE OR REPLACE TRIGGER TRG_MOV_INVENTARIO_AUDIT
AFTER INSERT ON MOVIMIENTOS_INVENTARIO
FOR EACH ROW
WHEN (NEW.MOTIVO NOT IN ('VENTA', 'ANULACION'))
BEGIN
    INSERT INTO AUDITORIA (
        ID_USUARIO, ACCION, TABLA_AFECTADA, ID_REGISTRO, DETALLE
    )
    VALUES (
        :NEW.ID_USUARIO,
        'CAMBIO_INVENTARIO',
        'MOVIMIENTOS_INVENTARIO',
        :NEW.ID_MOVIMIENTO,
        :NEW.TIPO_MOVIMIENTO || ' ' || :NEW.MOTIVO
        || ' producto ' || :NEW.ID_PRODUCTO
        || ': ' || :NEW.STOCK_ANTERIOR || ' -> ' || :NEW.STOCK_NUEVO
    );
END TRG_MOV_INVENTARIO_AUDIT;
/


-- =========================================================
-- 5. PROCEDIMIENTO: ANULAR FACTURA (RF09)
--
--    En una sola transaccion:
--      - marca la factura y la venta como ANULADA
--      - marca los pagos como ANULADO
--      - devuelve las unidades al inventario
--        (movimiento ENTRADA / ANULACION)
--      - registra el evento en AUDITORIA
--
--    No hace COMMIT: lo hace quien lo llama (Python).
--    Errores de negocio: ORA-20001 ... ORA-20004.
-- =========================================================

CREATE OR REPLACE PROCEDURE SP_ANULAR_FACTURA (
    p_id_factura IN NUMBER,
    p_id_usuario IN NUMBER,
    p_motivo     IN VARCHAR2
)
IS
    v_id_venta      VENTAS.ID_VENTA%TYPE;
    v_estado_fac    FACTURAS.ESTADO%TYPE;
    v_obs_fac       FACTURAS.OBSERVACIONES%TYPE;
    v_estado_venta  VENTAS.ESTADO%TYPE;
    v_devoluciones  NUMBER;
    v_stock_ant     PRODUCTOS.STOCK_ACTUAL%TYPE;
    v_motivo        VARCHAR2(250);
BEGIN
    v_motivo := SUBSTR(TRIM(p_motivo), 1, 250);

    IF v_motivo IS NULL THEN
        RAISE_APPLICATION_ERROR(
            -20001, 'Debes indicar el motivo de la anulacion.'
        );
    END IF;

    -- Bloquear factura
    BEGIN
        SELECT ID_VENTA, ESTADO, OBSERVACIONES
        INTO v_id_venta, v_estado_fac, v_obs_fac
        FROM FACTURAS
        WHERE ID_FACTURA = p_id_factura
        FOR UPDATE;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20002, 'La factura no existe.');
    END;

    IF v_estado_fac <> 'EMITIDA' THEN
        RAISE_APPLICATION_ERROR(
            -20003,
            'No se puede anular una factura con estado ' || v_estado_fac || '.'
        );
    END IF;

    -- Bloquear venta
    SELECT ESTADO
    INTO v_estado_venta
    FROM VENTAS
    WHERE ID_VENTA = v_id_venta
    FOR UPDATE;

    -- Si ya hubo devoluciones el inventario ya regreso parcialmente:
    -- anular ademas duplicaria las entradas.
    SELECT COUNT(*)
    INTO v_devoluciones
    FROM DEVOLUCIONES
    WHERE ID_VENTA = v_id_venta
      AND ESTADO = 'REGISTRADA';

    IF v_devoluciones > 0 THEN
        RAISE_APPLICATION_ERROR(
            -20004,
            'La venta tiene devoluciones registradas y no puede anularse.'
        );
    END IF;

    -- Devolver al inventario (en orden de producto para evitar
    -- bloqueos cruzados entre sesiones)
    FOR d IN (
        SELECT ID_PRODUCTO, SUM(CANTIDAD) AS CANTIDAD
        FROM DETALLES_VENTA
        WHERE ID_VENTA = v_id_venta
        GROUP BY ID_PRODUCTO
        ORDER BY ID_PRODUCTO
    ) LOOP
        SELECT STOCK_ACTUAL
        INTO v_stock_ant
        FROM PRODUCTOS
        WHERE ID_PRODUCTO = d.ID_PRODUCTO
        FOR UPDATE;

        UPDATE PRODUCTOS
        SET STOCK_ACTUAL = v_stock_ant + d.CANTIDAD
        WHERE ID_PRODUCTO = d.ID_PRODUCTO;

        INSERT INTO MOVIMIENTOS_INVENTARIO (
            ID_PRODUCTO, ID_USUARIO, ID_VENTA, TIPO_MOVIMIENTO, MOTIVO,
            CANTIDAD, STOCK_ANTERIOR, STOCK_NUEVO, OBSERVACIONES
        )
        VALUES (
            d.ID_PRODUCTO, p_id_usuario, v_id_venta, 'ENTRADA', 'ANULACION',
            d.CANTIDAD, v_stock_ant, v_stock_ant + d.CANTIDAD,
            'Anulacion de la venta ' || v_id_venta
        );
    END LOOP;

    UPDATE PAGOS
    SET ESTADO = 'ANULADO'
    WHERE ID_VENTA = v_id_venta;

    UPDATE VENTAS
    SET ESTADO = 'ANULADA'
    WHERE ID_VENTA = v_id_venta;

    UPDATE FACTURAS
    SET ESTADO = 'ANULADA',
        OBSERVACIONES = SUBSTR(
            CASE WHEN v_obs_fac IS NULL
                 THEN 'Anulacion: ' || v_motivo
                 ELSE v_obs_fac || ' | Anulacion: ' || v_motivo
            END, 1, 300)
    WHERE ID_FACTURA = p_id_factura;

    INSERT INTO AUDITORIA (
        ID_USUARIO, ACCION, TABLA_AFECTADA, ID_REGISTRO, DETALLE
    )
    VALUES (
        p_id_usuario, 'ANULACION_COMPROBANTE', 'FACTURAS', p_id_factura,
        'Venta ' || v_id_venta || ' anulada. Motivo: ' || v_motivo
    );
END SP_ANULAR_FACTURA;
/


-- =========================================================
-- FIN DEL BLOQUE 2
-- Verificacion rapida (deben aparecer 3 roles y 1 cliente):
--   SELECT NOMBRE FROM ROLES;
--   SELECT NOMBRE_COMPLETO FROM CLIENTES;
--   SELECT OBJECT_NAME, STATUS FROM USER_OBJECTS
--   WHERE OBJECT_TYPE IN ('PROCEDURE','FUNCTION','TRIGGER','VIEW');
-- =========================================================
