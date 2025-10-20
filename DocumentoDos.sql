-- Esquema base E-commerce (tablas y relaciones)

CREATE TABLE IF NOT EXISTS Categorias (
  id_categoria INT PRIMARY KEY AUTO_INCREMENT,
  nombre VARCHAR(100) NOT NULL UNIQUE,
  descripcion TEXT NULL
);

CREATE TABLE IF NOT EXISTS Proveedores (
  id_proveedor INT PRIMARY KEY AUTO_INCREMENT,
  nombre VARCHAR(150) NOT NULL,
  email_contacto VARCHAR(150) UNIQUE,
  telefono_contacto VARCHAR(30)
);

CREATE TABLE IF NOT EXISTS Clientes (
  id_cliente INT PRIMARY KEY AUTO_INCREMENT,
  nombre VARCHAR(100) NOT NULL,
  apellido VARCHAR(100) NOT NULL,
  email VARCHAR(150) NOT NULL UNIQUE,
  contrasena VARCHAR(255) NOT NULL,
  direccion_envio TEXT,
  fecha_registro DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS Productos (
  id_producto INT PRIMARY KEY AUTO_INCREMENT,
  id_categoria INT NOT NULL,
  id_proveedor INT NOT NULL,
  nombre VARCHAR(150) NOT NULL UNIQUE,
  descripcion TEXT,
  precio DECIMAL(10,2) NOT NULL,
  costo DECIMAL(10,2) NOT NULL,
  stock INT NOT NULL DEFAULT 0,
  sku VARCHAR(64) NOT NULL UNIQUE,
  fecha_creacion DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  activo TINYINT(1) NOT NULL DEFAULT 1,
  CONSTRAINT chk_productos_precio CHECK (precio > 0),
  CONSTRAINT chk_productos_costo CHECK (costo >= 0),
  CONSTRAINT chk_productos_stock CHECK (stock >= 0),
  CONSTRAINT fk_productos_categoria FOREIGN KEY (id_categoria) REFERENCES Categorias(id_categoria),
  CONSTRAINT fk_productos_proveedor FOREIGN KEY (id_proveedor) REFERENCES Proveedores(id_proveedor)
);

CREATE INDEX idx_productos_categoria ON Productos(id_categoria);
CREATE INDEX idx_productos_proveedor ON Productos(id_proveedor);

CREATE TABLE IF NOT EXISTS Ventas (
  id_venta INT PRIMARY KEY AUTO_INCREMENT,
  id_cliente INT NOT NULL,
  fecha_venta DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  estado ENUM('Pendiente de Pago','Procesando','Enviado','Entregado','Cancelado') NOT NULL,
  total DECIMAL(12,2) NOT NULL DEFAULT 0,
  CONSTRAINT chk_ventas_total CHECK (total >= 0),
  CONSTRAINT fk_ventas_cliente FOREIGN KEY (id_cliente) REFERENCES Clientes(id_cliente)
);

CREATE INDEX idx_ventas_cliente ON Ventas(id_cliente);
CREATE INDEX idx_ventas_fecha ON Ventas(fecha_venta);
CREATE INDEX idx_ventas_estado ON Ventas(estado);

CREATE TABLE IF NOT EXISTS Detalle_Ventas (
  id_detalle INT PRIMARY KEY AUTO_INCREMENT,
  id_venta INT NOT NULL,
  id_producto INT NOT NULL,
  cantidad INT NOT NULL,
  precio_unitario_congelado DECIMAL(10,2) NOT NULL,
  CONSTRAINT chk_detalle_cantidad CHECK (cantidad > 0),
  CONSTRAINT chk_detalle_precio CHECK (precio_unitario_congelado > 0),
  CONSTRAINT fk_detalle_venta FOREIGN KEY (id_venta) REFERENCES Ventas(id_venta),
  CONSTRAINT fk_detalle_producto FOREIGN KEY (id_producto) REFERENCES Productos(id_producto)
);

CREATE INDEX idx_detalle_venta_producto ON Detalle_Ventas(id_venta, id_producto);
CREATE INDEX idx_detalle_producto ON Detalle_Ventas(id_producto);



-- =========================
-- P1: Consulta - Canasta de Mercado (pares de productos)
-- =========================
SELECT
  LEAST(d1.id_producto, d2.id_producto) AS id_producto_A,
  GREATEST(d1.id_producto, d2.id_producto) AS id_producto_B,
  COUNT(DISTINCT d1.id_venta) AS frecuencia
FROM Detalle_Ventas d1
JOIN Detalle_Ventas d2
  ON d1.id_venta = d2.id_venta
 AND d1.id_producto < d2.id_producto
GROUP BY 1, 2
ORDER BY frecuencia DESC
LIMIT 5;

-- =========================
-- P2: Funcion - fn_ObtenerNivelLealtad
-- =========================
DROP FUNCTION IF EXISTS fn_ObtenerNivelLealtad;
CREATE FUNCTION fn_ObtenerNivelLealtad(p_id_cliente INT)
RETURNS VARCHAR(10)
DETERMINISTIC
READS SQL DATA
RETURN (
  CASE
    WHEN (SELECT COUNT(*) FROM Ventas v WHERE v.id_cliente = p_id_cliente) = 0 THEN 'Nuevo'
    WHEN (SELECT COALESCE(SUM(v.total), 0) FROM Ventas v WHERE v.id_cliente = p_id_cliente) >= 1000 THEN 'Oro'
    WHEN (SELECT COALESCE(SUM(v.total), 0) FROM Ventas v WHERE v.id_cliente = p_id_cliente) >= 300 THEN 'Plata'
    ELSE 'Bronce'
  END
);

-- Llamada de prueba
SELECT fn_ObtenerNivelLealtad(1) AS nivel;

-- =========================
-- P3: Procedimiento - sp_AplicarDescuentoPorCategoria
-- =========================
DROP PROCEDURE IF EXISTS sp_AplicarDescuentoPorCategoria;
CREATE PROCEDURE sp_AplicarDescuentoPorCategoria(
  IN p_id_categoria INT,
  IN p_porcentaje_descuento DECIMAL(5,2)
)
MODIFIES SQL DATA
BEGIN
  IF p_porcentaje_descuento < 0 OR p_porcentaje_descuento > 0.80 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'porcentaje_descuento fuera de rango (0 - 0.80)';
  END IF;

  START TRANSACTION;
    UPDATE Productos
    SET precio = precio * (1 - p_porcentaje_descuento)
    WHERE id_categoria = p_id_categoria;
  COMMIT;
END;

-- Llamada de prueba
CALL sp_AplicarDescuentoPorCategoria(1, 0.10);

-- =========================
-- P4: Trigger - Prevenir Stock Negativo
-- =========================
DROP TRIGGER IF EXISTS trg_controlar_stock_antes_de_venta;
CREATE TRIGGER trg_controlar_stock_antes_de_venta
BEFORE INSERT ON Detalle_Ventas
FOR EACH ROW
BEGIN
  DECLARE v_stock INT;

  SELECT p.stock INTO v_stock
  FROM Productos p
  WHERE p.id_producto = NEW.id_producto
  FOR UPDATE;

  IF v_stock IS NULL THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = CONCAT('Error: Producto ', NEW.id_producto, ' no existe');
  END IF;

  IF NEW.cantidad > v_stock THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = CONCAT('Error: Stock insuficiente para el producto ', NEW.id_producto);
  END IF;
END;

-- Insercion de prueba (puede fallar segun datos existentes)
INSERT INTO Detalle_Ventas (id_venta, id_producto, cantidad, precio_unitario_congelado)
VALUES (999999, 1, 999999, 1.00);

-- =========================
-- P5: Evento - Archivar Ventas Antiguas
-- =========================
CREATE TABLE IF NOT EXISTS Ventas_Historicas LIKE Ventas;
SET GLOBAL event_scheduler = ON;

CREATE EVENT IF NOT EXISTS evt_archivar_ventas_antiguas
ON SCHEDULE EVERY 1 MONTH
STARTS DATE_ADD(DATE_FORMAT(CURRENT_DATE, '%Y-%m-01'), INTERVAL 1 MONTH)
DO
BEGIN
  START TRANSACTION;
    INSERT INTO Ventas_Historicas
    SELECT *
    FROM Ventas
    WHERE estado IN ('Entregado','Cancelado')
      AND fecha_venta < (CURRENT_DATE - INTERVAL 5 YEAR);

    DELETE v
    FROM Ventas v
    WHERE v.estado IN ('Entregado','Cancelado')
      AND v.fecha_venta < (CURRENT_DATE - INTERVAL 5 YEAR);
  COMMIT;
END;