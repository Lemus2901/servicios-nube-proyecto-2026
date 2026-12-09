swagger: "2.0"
info:
  title: NexaCloud API
  description: API de galería y registro de empleados. Requiere API key (x-api-key).
  version: "1.0.0"
schemes:
  - https
produces:
  - application/json

securityDefinitions:
  api_key:
    type: apiKey
    name: x-api-key
    in: header

paths:
  /imagenes:
    get:
      operationId: getImagenes
      summary: Lista las URLs firmadas de las imágenes corporativas
      security:
        - api_key: []
      x-google-backend:
        address: ${uri_imagenes}
        jwt_audience: ${uri_imagenes}
        path_translation: CONSTANT_ADDRESS
      responses:
        "200":
          description: Lista de URLs firmadas
          schema:
            type: object
            properties:
              images:
                type: array
                items:
                  type: string
        "403":
          description: Falta la API key o no es válida

  /empleados:
    post:
      operationId: postEmpleados
      summary: Registra un empleado en la base de datos
      security:
        - api_key: []
      consumes:
        - application/json
      parameters:
        - in: body
          name: empleado
          required: true
          schema:
            type: object
            required:
              - nombre
              - apellido
              - fecha_nacimiento
              - direccion
              - correo_electronico
              - cargo
            properties:
              nombre:
                type: string
              apellido:
                type: string
              fecha_nacimiento:
                type: string
              direccion:
                type: string
              correo_electronico:
                type: string
              cargo:
                type: string
      x-google-backend:
        address: ${uri_registro}
        jwt_audience: ${uri_registro}
        path_translation: CONSTANT_ADDRESS
      responses:
        "201":
          description: Empleado registrado
        "400":
          description: Faltan campos obligatorios
        "403":
          description: Falta la API key o no es válida
