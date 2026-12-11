-- =========================================================
-- SGV - BLOQUE 3: CATALOGO DE PRODUCTOS DE EJEMPLO
--
-- Ejecutar DESPUES de:
--   1) procedimientos.sql
--   2) bloque2_datos_y_plsql.sql
--   3) python -m services.crear_usuarios_iniciales
--      (el stock inicial se registra a nombre del administrador)
--
-- Se puede ejecutar varias veces: no duplica productos
-- (se identifican por CODIGO). Edita los precios a tu gusto
-- o borra lo que no necesites desde la pantalla Productos.
-- =========================================================

-- Categorias
INSERT INTO CATEGORIAS (NOMBRE, DESCRIPCION)
SELECT c.n, c.d FROM (
    SELECT 'Tecnologia' n, 'Accesorios y equipos' d FROM DUAL UNION ALL
    SELECT 'Papeleria', 'Utiles de oficina y escolares' FROM DUAL UNION ALL
    SELECT 'Aseo', 'Productos de limpieza' FROM DUAL UNION ALL
    SELECT 'Bebidas', 'Gaseosas, agua y jugos' FROM DUAL UNION ALL
    SELECT 'Alimentos', 'Abarrotes y snacks' FROM DUAL UNION ALL
    SELECT 'Hogar', 'Articulos para el hogar' FROM DUAL
) c
WHERE NOT EXISTS (SELECT 1 FROM CATEGORIAS x WHERE x.NOMBRE = c.n);

COMMIT;

DECLARE
    v_admin NUMBER;

    PROCEDURE p (
        p_cat    VARCHAR2, p_cod  VARCHAR2, p_nom VARCHAR2,
        p_compra NUMBER,   p_venta NUMBER,  p_iva NUMBER,
        p_stock  NUMBER,   p_min   NUMBER
    ) IS
        v_idcat  NUMBER;
        v_idprod NUMBER;
        v_n      NUMBER;
    BEGIN
        SELECT COUNT(*) INTO v_n FROM PRODUCTOS WHERE CODIGO = p_cod;
        IF v_n > 0 THEN
            RETURN;
        END IF;

        SELECT ID_CATEGORIA INTO v_idcat
        FROM CATEGORIAS WHERE NOMBRE = p_cat;

        INSERT INTO PRODUCTOS (
            ID_CATEGORIA, CODIGO, NOMBRE, PRECIO_COMPRA, PRECIO_VENTA,
            IMPUESTO_PCT, STOCK_ACTUAL, STOCK_MINIMO
        )
        VALUES (
            v_idcat, p_cod, p_nom, p_compra, p_venta,
            p_iva, p_stock, p_min
        )
        RETURNING ID_PRODUCTO INTO v_idprod;

        -- El stock inicial queda en el historial de inventario
        IF p_stock > 0 THEN
            INSERT INTO MOVIMIENTOS_INVENTARIO (
                ID_PRODUCTO, ID_USUARIO, TIPO_MOVIMIENTO, MOTIVO,
                CANTIDAD, STOCK_ANTERIOR, STOCK_NUEVO, OBSERVACIONES
            )
            VALUES (
                v_idprod, v_admin, 'ENTRADA', 'COMPRA',
                p_stock, 0, p_stock, 'Stock inicial'
            );
        END IF;
    END p;
BEGIN
    SELECT MIN(U.ID_USUARIO) INTO v_admin
    FROM USUARIOS U
    INNER JOIN ROLES R ON R.ID_ROL = U.ID_ROL
    WHERE R.NOMBRE = 'ADMINISTRADOR' AND U.ESTADO = 'A';

    IF v_admin IS NULL THEN
        RAISE_APPLICATION_ERROR(
            -20010,
            'Crea primero el administrador: python -m services.crear_usuarios_iniciales'
        );
    END IF;

    -- categoria, codigo, nombre, compra, venta, IVA %, stock, minimo
    -- Tecnologia (IVA 19)
    p('Tecnologia','TEC-001','Mouse inalambrico USB',        25000,  35000, 19, 25, 5);
    p('Tecnologia','TEC-002','Teclado USB',                  40000,  60000, 19, 15, 5);
    p('Tecnologia','TEC-003','Audifonos con microfono',      30000,  49900, 19, 12, 4);
    p('Tecnologia','TEC-004','Memoria USB 32GB',             18000,  29900, 19, 30, 8);
    p('Tecnologia','TEC-005','Cable HDMI 1.5m',               9000,  17900, 19, 20, 5);
    p('Tecnologia','TEC-006','Cargador USB-C 20W',           22000,  39900, 19,  3, 5);  -- stock bajo
    -- Papeleria (IVA 19)
    p('Papeleria','PAP-001','Cuaderno 100 hojas rayado',      3500,   6000, 19, 60, 15);
    p('Papeleria','PAP-002','Resma papel carta 500 hojas',   14000,  21000, 19, 40, 10);
    p('Papeleria','PAP-003','Lapicero azul x12',              6000,  10500, 19, 35, 10);
    p('Papeleria','PAP-004','Marcador permanente negro',      1800,   3500, 19, 80, 20);
    p('Papeleria','PAP-005','Carpeta plastica oficio',        1500,   3000, 19, 50, 15);
    p('Papeleria','PAP-006','Pegante en barra 40g',           2200,   4200, 19,  4, 10);  -- stock bajo
    -- Aseo (IVA 19)
    p('Aseo','ASE-001','Jabon liquido manos 500ml',           5500,   9500, 19, 30, 8);
    p('Aseo','ASE-002','Detergente en polvo 1kg',             7500,  12500, 19, 45, 10);
    p('Aseo','ASE-003','Desinfectante pisos 1L',              4800,   8500, 19, 35, 10);
    p('Aseo','ASE-004','Papel higienico x12',                13000,  19900, 19, 50, 12);
    p('Aseo','ASE-005','Esponja multiusos x3',                2000,   4000, 19, 70, 15);
    -- Bebidas (IVA 19)
    p('Bebidas','BEB-001','Agua botella 600ml',               1200,   2500, 19, 120, 30);
    p('Bebidas','BEB-002','Gaseosa cola 1.5L',                3800,   6500, 19,  60, 20);
    p('Bebidas','BEB-003','Jugo de naranja 1L',               3200,   5500, 19,  40, 12);
    p('Bebidas','BEB-004','Bebida energizante 473ml',         4500,   7500, 19,  36, 12);
    p('Bebidas','BEB-005','Te frio 400ml',                    1800,   3500, 19,   6, 15);  -- stock bajo
    -- Alimentos (IVA 0 en canasta basica, 19 en snacks)
    p('Alimentos','ALI-001','Arroz blanco 1kg',               3200,   4800,  0, 80, 20);
    p('Alimentos','ALI-002','Aceite vegetal 1L',              9500,  13900,  0, 40, 10);
    p('Alimentos','ALI-003','Azucar 1kg',                     3000,   4500,  0, 60, 15);
    p('Alimentos','ALI-004','Pasta espagueti 500g',           2500,   4200,  0, 55, 15);
    p('Alimentos','ALI-005','Papas fritas 150g',              3000,   5200, 19, 45, 12);
    p('Alimentos','ALI-006','Galletas de chocolate x6',       2200,   3900, 19, 50, 15);
    -- Hogar (IVA 19)
    p('Hogar','HOG-001','Vaso de vidrio x6',                 12000,  19900, 19, 18, 5);
    p('Hogar','HOG-002','Bombillo LED 9W',                    3500,   6500, 19, 60, 15);
    p('Hogar','HOG-003','Extension electrica 3m',            11000,  18900, 19, 15, 5);
    p('Hogar','HOG-004','Escoba',                             6000,  10900, 19, 22, 6);

    COMMIT;
END;
/

-- Verificacion:
--   SELECT C.NOMBRE, COUNT(*) FROM PRODUCTOS P
--   JOIN CATEGORIAS C ON C.ID_CATEGORIA = P.ID_CATEGORIA GROUP BY C.NOMBRE;
--   (deben salir 32 productos; 3 quedan en alerta de stock bajo)
