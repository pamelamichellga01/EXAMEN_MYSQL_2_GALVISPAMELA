-- ========================================================
-- LISTA DE SINTAXIS MYSQL - PROCEDIMIENTOS Y LLAMADAS
-- Proyecto Base de Datos E-commerce
-- Compatible con DBeaver (sin delimiters)
-- ========================================================

-- Selecciona la base de datos para trabajar
USE Ecommerce_PMA;

-- ========================================================
-- 1. TRIGGERS - SINTAXIS Y EJEMPLOS
-- ========================================================

-- Trigger BEFORE INSERT
CREATE TRIGGER trg_validar_email_cliente
BEFORE INSERT ON clientes
FOR EACH ROW
BEGIN
    IF NEW.email NOT REGEXP '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$' THEN
        SIGNAL SQLSTATE '45000' 
        SET MESSAGE_TEXT = 'Formato de email inválido';
    END IF;
END;

-- Trigger AFTER INSERT
CREATE TRIGGER trg_actualizar_stock_despues_venta
AFTER INSERT ON detalle_ventas
FOR EACH ROW
BEGIN
    UPDATE productos 
    SET stock = stock - NEW.cantidad
    WHERE id_producto = NEW.id_producto;
END;

-- Trigger BEFORE UPDATE
CREATE TRIGGER trg_validar_precio_positivo
BEFORE UPDATE ON productos
FOR EACH ROW
BEGIN
    IF NEW.precio <= 0 THEN
        SIGNAL SQLSTATE '45000' 
        SET MESSAGE_TEXT = 'El precio debe ser mayor a 0';
    END IF;
END;

-- Trigger AFTER DELETE
CREATE TRIGGER trg_log_eliminacion_cliente
AFTER DELETE ON clientes
FOR EACH ROW
BEGIN
    INSERT INTO log_eliminaciones (tabla, id_registro, usuario, fecha)
    VALUES ('clientes', OLD.id_cliente, USER(), NOW());
END;

-- ========================================================
-- 2. PROCEDIMIENTOS ALMACENADOS - SINTAXIS Y EJEMPLOS
-- ========================================================

-- Procedimiento simple sin parámetros
CREATE PROCEDURE sp_contar_clientes()
BEGIN
    SELECT COUNT(*) AS total_clientes FROM clientes WHERE activo = TRUE;
END;

-- Procedimiento con parámetros IN
CREATE PROCEDURE sp_buscar_cliente_por_email(IN p_email VARCHAR(150))
BEGIN
    SELECT * FROM clientes WHERE email = p_email AND activo = TRUE;
END;

-- Procedimiento con parámetros OUT
CREATE PROCEDURE sp_obtener_total_ventas(OUT p_total DECIMAL(10,2))
BEGIN
    SELECT COALESCE(SUM(total), 0) INTO p_total FROM ventas WHERE estado = 'Entregado';
END;

-- Procedimiento con parámetros INOUT
CREATE PROCEDURE sp_incrementar_contador(INOUT p_contador INT)
BEGIN
    SET p_contador = p_contador + 1;
END;

-- Procedimiento con múltiples parámetros y lógica compleja
CREATE PROCEDURE sp_procesar_venta(
    IN p_id_cliente INT,
    IN p_id_producto INT,
    IN p_cantidad INT,
    OUT p_id_venta INT,
    OUT p_resultado VARCHAR(200)
)
BEGIN
    DECLARE v_stock_disponible INT DEFAULT 0;
    DECLARE v_precio DECIMAL(10,2) DEFAULT 0;
    DECLARE v_total DECIMAL(10,2) DEFAULT 0;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_resultado = 'Error al procesar la venta';
        SET p_id_venta = 0;
    END;
    
    START TRANSACTION;
    
    -- Verificar stock
    SELECT stock, precio INTO v_stock_disponible, v_precio
    FROM productos WHERE id_producto = p_id_producto;
    
    IF v_stock_disponible < p_cantidad THEN
        SET p_resultado = 'Stock insuficiente';
        SET p_id_venta = 0;
        ROLLBACK;
    ELSE
        SET v_total = v_precio * p_cantidad;
        
        -- Crear venta
        INSERT INTO ventas (id_cliente, total, estado)
        VALUES (p_id_cliente, v_total, 'Pendiente');
        
        SET p_id_venta = LAST_INSERT_ID();
        
        -- Crear detalle
        INSERT INTO detalle_ventas (id_venta, id_producto, cantidad, precio_unitario_congelado, total)
        VALUES (p_id_venta, p_id_producto, p_cantidad, v_precio, v_total);
        
        SET p_resultado = 'Venta procesada exitosamente';
        COMMIT;
    END IF;
END;

-- ========================================================
-- 3. FUNCIONES - SINTAXIS Y EJEMPLOS
-- ========================================================

-- Función determinística
CREATE FUNCTION fn_calcular_edad(fecha_nacimiento DATE)
RETURNS INT
DETERMINISTIC
BEGIN
    DECLARE edad INT DEFAULT 0;
    
    IF fecha_nacimiento IS NULL THEN
        RETURN NULL;
    END IF;
    
    SET edad = TIMESTAMPDIFF(YEAR, fecha_nacimiento, CURDATE());
    
    IF DATE_FORMAT(CURDATE(), '%m%d') < DATE_FORMAT(fecha_nacimiento, '%m%d') THEN
        SET edad = edad - 1;
    END IF;
    
    RETURN edad;
END;

-- Función que lee datos
CREATE FUNCTION fn_obtener_nombre_cliente(p_id_cliente INT)
RETURNS VARCHAR(200)
READS SQL DATA
BEGIN
    DECLARE nombre_completo VARCHAR(200);
    
    SELECT CONCAT(nombre, ' ', apellido) INTO nombre_completo
    FROM clientes 
    WHERE id_cliente = p_id_cliente;
    
    RETURN COALESCE(nombre_completo, 'Cliente no encontrado');
END;

-- Función con validación
CREATE FUNCTION fn_validar_email(p_email VARCHAR(255))
RETURNS BOOLEAN
DETERMINISTIC
BEGIN
    IF p_email REGEXP '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$' THEN
        RETURN TRUE;
    ELSE
        RETURN FALSE;
    END IF;
END;

-- Función que calcula descuentos
CREATE FUNCTION fn_calcular_descuento(total_compra DECIMAL(10,2), nivel_cliente VARCHAR(20))
RETURNS DECIMAL(10,2)
DETERMINISTIC
BEGIN
    DECLARE descuento DECIMAL(10,2) DEFAULT 0;
    
    CASE nivel_cliente
        WHEN 'Oro' THEN SET descuento = total_compra * 0.15;
        WHEN 'Plata' THEN SET descuento = total_compra * 0.10;
        WHEN 'Bronce' THEN SET descuento = total_compra * 0.05;
        ELSE SET descuento = 0;
    END CASE;
    
    RETURN descuento;
END;

-- ========================================================
-- 4. EVENTOS - SINTAXIS Y EJEMPLOS
-- ========================================================

-- Activar el programador de eventos
SET GLOBAL event_scheduler = ON;

-- Evento que se ejecuta cada hora
CREATE EVENT evt_limpiar_logs_hourly
ON SCHEDULE EVERY 1 HOUR
STARTS '2024-01-01 00:00:00'
DO
BEGIN
    DELETE FROM log_cambios_estado 
    WHERE fecha_cambio < DATE_SUB(NOW(), INTERVAL 24 HOUR);
END;

-- Evento que se ejecuta diariamente
CREATE EVENT evt_actualizar_estadisticas_daily
ON SCHEDULE EVERY 1 DAY
STARTS '2024-01-01 02:00:00'
DO
BEGIN
    UPDATE clientes 
    SET nivel_lealtad = CASE 
        WHEN total_gastado >= 1500000 THEN 'Oro'
        WHEN total_gastado >= 500000 THEN 'Plata'
        ELSE 'Bronce'
    END;
END;

-- Evento que se ejecuta semanalmente
CREATE EVENT evt_generar_reporte_semanal
ON SCHEDULE EVERY 1 WEEK
STARTS '2024-01-07 06:00:00'
DO
BEGIN
    INSERT INTO reportes_semanales (fecha_inicio, fecha_fin, total_ventas, total_clientes)
    SELECT 
        DATE_SUB(CURDATE(), INTERVAL 7 DAY),
        CURDATE(),
        COUNT(*),
        COUNT(DISTINCT id_cliente)
    FROM ventas 
    WHERE fecha_venta >= DATE_SUB(CURDATE(), INTERVAL 7 DAY);
END;

-- Evento que se ejecuta mensualmente
CREATE EVENT evt_archivar_datos_antiguos
ON SCHEDULE EVERY 1 MONTH
STARTS '2024-02-01 03:00:00'
DO
BEGIN
    -- Archivar ventas antiguas
    INSERT INTO archivo_ventas_historicas
    SELECT * FROM ventas 
    WHERE fecha_venta < DATE_SUB(NOW(), INTERVAL 1 YEAR);
    
    -- Eliminar ventas archivadas
    DELETE FROM ventas 
    WHERE fecha_venta < DATE_SUB(NOW(), INTERVAL 1 YEAR);
END;

-- ========================================================
-- 5. SEGURIDAD - ROLES Y USUARIOS
-- ========================================================

-- Crear roles
CREATE ROLE IF NOT EXISTS 'administrador';
CREATE ROLE IF NOT EXISTS 'vendedor';
CREATE ROLE IF NOT EXISTS 'analista';

-- Asignar privilegios a roles
GRANT ALL PRIVILEGES ON Ecommerce_PMA.* TO 'administrador';
GRANT SELECT, INSERT, UPDATE ON Ecommerce_PMA.ventas TO 'vendedor';
GRANT SELECT ON Ecommerce_PMA.* TO 'analista';

-- Crear usuarios
CREATE USER IF NOT EXISTS 'admin_user'@'localhost' IDENTIFIED BY 'Admin123!';
CREATE USER IF NOT EXISTS 'ventas_user'@'localhost' IDENTIFIED BY 'Ventas123!';
CREATE USER IF NOT EXISTS 'reportes_user'@'localhost' IDENTIFIED BY 'Reportes123!';

-- Asignar roles a usuarios
GRANT 'administrador' TO 'admin_user'@'localhost';
GRANT 'vendedor' TO 'ventas_user'@'localhost';
GRANT 'analista' TO 'reportes_user'@'localhost';

-- Activar roles por defecto
ALTER USER 'admin_user'@'localhost' DEFAULT ROLE 'administrador';
ALTER USER 'ventas_user'@'localhost' DEFAULT ROLE 'vendedor';
ALTER USER 'reportes_user'@'localhost' DEFAULT ROLE 'analista';

-- ========================================================
-- 6. CONSULTAS AVANZADAS - EJEMPLOS
-- ========================================================

-- Consulta con CTE (Common Table Expression)
WITH ventas_por_mes AS (
    SELECT 
        DATE_FORMAT(fecha_venta, '%Y-%m') AS mes,
        COUNT(*) AS total_ventas,
        SUM(total) AS ingresos_totales
    FROM ventas
    WHERE estado = 'Entregado'
    GROUP BY DATE_FORMAT(fecha_venta, '%Y-%m')
)
SELECT 
    mes,
    total_ventas,
    ingresos_totales,
    LAG(ingresos_totales) OVER (ORDER BY mes) AS ingresos_mes_anterior,
    ROUND(((ingresos_totales - LAG(ingresos_totales) OVER (ORDER BY mes)) / 
           LAG(ingresos_totales) OVER (ORDER BY mes)) * 100, 2) AS crecimiento_porcentual
FROM ventas_por_mes
ORDER BY mes DESC;

-- Consulta con window functions
SELECT 
    id_cliente,
    CONCAT(nombre, ' ', apellido) AS nombre_completo,
    total_gastado,
    ROW_NUMBER() OVER (ORDER BY total_gastado DESC) AS ranking_gasto,
    RANK() OVER (ORDER BY total_gastado DESC) AS posicion_ranking,
    DENSE_RANK() OVER (ORDER BY total_gastado DESC) AS posicion_densa,
    PERCENT_RANK() OVER (ORDER BY total_gastado DESC) AS percentil_ranking
FROM clientes
WHERE activo = TRUE
ORDER BY total_gastado DESC;

-- Consulta con subconsultas correlacionadas
SELECT 
    p.id_producto,
    p.nombre,
    p.precio,
    (SELECT COUNT(*) FROM detalle_ventas dv 
     WHERE dv.id_producto = p.id_producto) AS veces_vendido,
    (SELECT AVG(dv2.cantidad) FROM detalle_ventas dv2 
     WHERE dv2.id_producto = p.id_producto) AS promedio_cantidad_venta
FROM productos p
WHERE p.activo = TRUE;

-- ========================================================
-- 7. CÓMO LLAMAR LOS PROCEDIMIENTOS Y FUNCIONES
-- ========================================================

-- Llamar procedimiento sin parámetros
CALL sp_contar_clientes();

-- Llamar procedimiento con parámetros IN
CALL sp_buscar_cliente_por_email('ana.gomez@mail.com');

-- Llamar procedimiento con parámetros OUT
SET @total_ventas = 0;
CALL sp_obtener_total_ventas(@total_ventas);
SELECT @total_ventas AS total_ventas;

-- Llamar procedimiento con múltiples parámetros
SET @id_venta_nueva = 0;
SET @resultado = '';
CALL sp_procesar_venta(1, 1, 2, @id_venta_nueva, @resultado);
SELECT @id_venta_nueva AS id_venta, @resultado AS resultado;

-- Llamar función en SELECT
SELECT 
    id_cliente,
    nombre,
    fn_calcular_edad(fecha_nacimiento) AS edad
FROM clientes;

-- Usar función en WHERE
SELECT * FROM clientes 
WHERE fn_validar_email(email) = TRUE;

-- Usar función en cálculo
SELECT 
    id_cliente,
    total_gastado,
    nivel_lealtad,
    fn_calcular_descuento(total_gastado, nivel_lealtad) AS descuento_aplicable
FROM clientes;

-- ========================================================
-- 8. MANEJO DE TRANSACCIONES
-- ========================================================

-- Transacción básica
START TRANSACTION;

INSERT INTO clientes (nombre, apellido, email, contraseña) 
VALUES ('Juan', 'Pérez', 'juan.perez@email.com', 'password123');

INSERT INTO ventas (id_cliente, total, estado) 
VALUES (LAST_INSERT_ID(), 100.00, 'Pendiente');

COMMIT;

-- Transacción con rollback en caso de error
START TRANSACTION;

DECLARE EXIT HANDLER FOR SQLEXCEPTION
BEGIN
    ROLLBACK;
    SELECT 'Error en la transacción' AS mensaje;
END;

UPDATE productos SET stock = stock - 5 WHERE id_producto = 1;
INSERT INTO detalle_ventas (id_venta, id_producto, cantidad, precio_unitario_congelado, total)
VALUES (1, 1, 5, 20.00, 100.00);

COMMIT;

-- ========================================================
-- 9. ÍNDICES Y OPTIMIZACIÓN
-- ========================================================

-- Crear índices simples
CREATE INDEX idx_clientes_email ON clientes(email);
CREATE INDEX idx_ventas_fecha ON ventas(fecha_venta);
CREATE INDEX idx_productos_categoria ON productos(id_categoria);

-- Crear índices compuestos
CREATE INDEX idx_ventas_cliente_fecha ON ventas(id_cliente, fecha_venta);
CREATE INDEX idx_detalle_venta_producto ON detalle_ventas(id_venta, id_producto);

-- Crear índice único
CREATE UNIQUE INDEX idx_clientes_email_unique ON clientes(email);

-- Optimizar tablas
OPTIMIZE TABLE clientes, ventas, productos, detalle_ventas;

-- Analizar tablas para estadísticas
ANALYZE TABLE clientes, ventas, productos, detalle_ventas;

-- ========================================================
-- 10. VISTAS - CREACIÓN Y USO
-- ========================================================

-- Crear vista simple
CREATE VIEW v_clientes_activos AS
SELECT 
    id_cliente,
    CONCAT(nombre, ' ', apellido) AS nombre_completo,
    email,
    total_gastado,
    nivel_lealtad
FROM clientes
WHERE activo = TRUE;

-- Crear vista compleja
CREATE VIEW v_resumen_ventas_mensual AS
SELECT 
    DATE_FORMAT(v.fecha_venta, '%Y-%m') AS mes,
    COUNT(*) AS total_ventas,
    SUM(v.total) AS ingresos_totales,
    COUNT(DISTINCT v.id_cliente) AS clientes_unicos,
    AVG(v.total) AS promedio_venta
FROM ventas v
WHERE v.estado = 'Entregado'
GROUP BY DATE_FORMAT(v.fecha_venta, '%Y-%m');

-- Usar vistas
SELECT * FROM v_clientes_activos WHERE nivel_lealtad = 'Oro';
SELECT * FROM v_resumen_ventas_mensual ORDER BY mes DESC;

-- ========================================================
-- 11. CURSORES - EJEMPLO PRÁCTICO
-- ========================================================

CREATE PROCEDURE sp_procesar_clientes_con_cursor()
BEGIN
    DECLARE done INT DEFAULT FALSE;
    DECLARE v_id_cliente INT;
    DECLARE v_nombre VARCHAR(100);
    DECLARE v_total_gastado DECIMAL(10,2);
    
    DECLARE cliente_cursor CURSOR FOR
        SELECT id_cliente, nombre, total_gastado
        FROM clientes
        WHERE activo = TRUE;
    
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET done = TRUE;
    
    CREATE TEMPORARY TABLE temp_procesamiento (
        id_cliente INT,
        nombre VARCHAR(100),
        total_gastado DECIMAL(10,2),
        categoria VARCHAR(20)
    );
    
    OPEN cliente_cursor;
    
    read_loop: LOOP
        FETCH cliente_cursor INTO v_id_cliente, v_nombre, v_total_gastado;
        
        IF done THEN
            LEAVE read_loop;
        END IF;
        
        INSERT INTO temp_procesamiento (id_cliente, nombre, total_gastado, categoria)
        VALUES (v_id_cliente, v_nombre, v_total_gastado, 
                CASE 
                    WHEN v_total_gastado >= 1000000 THEN 'VIP'
                    WHEN v_total_gastado >= 500000 THEN 'Premium'
                    ELSE 'Regular'
                END);
    END LOOP;
    
    CLOSE cliente_cursor;
    
    SELECT * FROM temp_procesamiento ORDER BY total_gastado DESC;
    
    DROP TEMPORARY TABLE temp_procesamiento;
END;

-- ========================================================
-- 12. HANDLERS Y MANEJO DE ERRORES
-- ========================================================

CREATE PROCEDURE sp_ejemplo_manejo_errores()
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SELECT 'Error SQL detectado' AS mensaje, SQLSTATE, SQLERRM;
    END;
    
    DECLARE EXIT HANDLER FOR SQLWARNING
    BEGIN
        SELECT 'Advertencia SQL detectada' AS mensaje;
    END;
    
    DECLARE CONTINUE HANDLER FOR NOT FOUND
    BEGIN
        SELECT 'No se encontraron registros' AS mensaje;
    END;
    
    START TRANSACTION;
    
    -- Operaciones que pueden generar errores
    INSERT INTO clientes (nombre, apellido, email, contraseña)
    VALUES ('Test', 'Usuario', 'test@email.com', 'password');
    
    COMMIT;
END;

-- ========================================================
-- 13. VARIABLES Y CONTROL DE FLUJO
-- ========================================================

CREATE PROCEDURE sp_ejemplo_control_flujo()
BEGIN
    DECLARE v_contador INT DEFAULT 0;
    DECLARE v_total_clientes INT DEFAULT 0;
    
    -- Obtener total de clientes
    SELECT COUNT(*) INTO v_total_clientes FROM clientes;
    
    -- WHILE loop
    WHILE v_contador < 5 DO
        SET v_contador = v_contador + 1;
        SELECT CONCAT('Iteración: ', v_contador) AS mensaje;
    END WHILE;
    
    -- IF-THEN-ELSE
    IF v_total_clientes > 100 THEN
        SELECT 'Tenemos muchos clientes' AS mensaje;
    ELSEIF v_total_clientes > 50 THEN
        SELECT 'Tenemos algunos clientes' AS mensaje;
    ELSE
        SELECT 'Tenemos pocos clientes' AS mensaje;
    END IF;
    
    -- CASE
    SELECT 
        CASE v_total_clientes
            WHEN 0 THEN 'Sin clientes'
            WHEN 1 THEN 'Un cliente'
            WHEN 2 THEN 'Dos clientes'
            ELSE CONCAT(v_total_clientes, ' clientes')
        END AS mensaje_clientes;
END;

-- ========================================================
-- 14. EJEMPLOS DE LLAMADAS PRÁCTICAS
-- ========================================================

-- Ejemplo 1: Procesar una nueva venta
SET @id_venta_resultado = 0;
SET @mensaje_resultado = '';
CALL sp_procesar_venta(1, 1, 3, @id_venta_resultado, @mensaje_resultado);
SELECT @id_venta_resultado AS 'ID Venta Creada', @mensaje_resultado AS 'Resultado';

-- Ejemplo 2: Obtener estadísticas
SET @total_ingresos = 0;
CALL sp_obtener_total_ventas(@total_ingresos);
SELECT CONCAT('Total de ventas: $', FORMAT(@total_ingresos, 2)) AS 'Resumen Financiero';

-- Ejemplo 3: Usar funciones en consultas complejas
SELECT 
    c.nombre,
    c.email,
    fn_calcular_edad(c.fecha_nacimiento) AS edad,
    c.total_gastado,
    fn_calcular_descuento(c.total_gastado, c.nivel_lealtad) AS descuento_disponible,
    (c.total_gastado - fn_calcular_descuento(c.total_gastado, c.nivel_lealtad)) AS total_con_descuento
FROM clientes c
WHERE c.activo = TRUE
ORDER BY c.total_gastado DESC
LIMIT 10;

-- Ejemplo 4: Usar vistas en reportes
SELECT 
    mes,
    total_ventas,
    CONCAT('$', FORMAT(ingresos_totales, 2)) AS ingresos_formateados,
    clientes_unicos,
    CONCAT('$', FORMAT(promedio_venta, 2)) AS promedio_venta_formateado
FROM v_resumen_ventas_mensual
WHERE mes >= '2024-01'
ORDER BY mes DESC;

-- ========================================================
-- 15. COMANDOS DE MANTENIMIENTO
-- ========================================================

-- Verificar el estado de los eventos
SHOW EVENTS;

-- Verificar procedimientos almacenados
SHOW PROCEDURE STATUS WHERE Db = 'Ecommerce_PMA';

-- Verificar funciones
SHOW FUNCTION STATUS WHERE Db = 'Ecommerce_PMA';

-- Verificar triggers
SHOW TRIGGERS;

-- Verificar usuarios y roles
SELECT User, Host FROM mysql.user WHERE User LIKE '%user';

-- Verificar privilegios de un usuario
SHOW GRANTS FOR 'admin_user'@'localhost';

-- ========================================================
-- NOTAS IMPORTANTES PARA DBEAVER
-- ========================================================

/*
1. DBeaver maneja automáticamente los delimiters, no es necesario usar DELIMITER $$

2. Para ejecutar múltiples declaraciones, selecciona todo el bloque y ejecuta

3. Los procedimientos y funciones se crean directamente sin delimiters especiales

4. Para ver los resultados de procedimientos con parámetros OUT, usa variables de sesión (@variable)

5. Los eventos requieren que el event_scheduler esté activado: SET GLOBAL event_scheduler = ON;

6. Los roles y usuarios se crean a nivel de servidor, no de base de datos

7. Para debugging, usa SELECT con mensajes descriptivos en lugar de SIGNAL cuando sea posible

8. Las transacciones se manejan automáticamente en DBeaver, pero puedes usar START TRANSACTION explícitamente
*/