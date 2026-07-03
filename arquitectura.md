# Arquitectura Azure: Sistema de Optimización de Asignación de Compras (Con Microsoft Foundry)
 
**Fecha:** 2026-07-03  
**Proyecto:** Plataforma de Optimización de Compras Codelco con Interfaz Web y Chatbot  
**Modo Arquitectura:** Azure Cloud Native + Microsoft Foundry  
 
---
 
## 1. Resumen Ejecutivo
 
Se propone una arquitectura Azure **escalable, simple y segura** que permite a compradores y analistas:
 
- **Subir archivos Excel** con ofertas de proveedores y datos de compra
- **Validar automáticamente** la integridad y completitud de datos
- **Ejecutar modelos de optimización** (HiGHS) en escenarios independientes (costo, tiempo, costo+tiempo, etc.)
- **Visualizar resultados** con KPIs y gráficos interactivos
- **Consultar resultados** mediante un chatbot alimentado por **Microsoft Foundry**
 
La arquitectura utiliza **patrones cloud-native** (sin servidores, escalado automático, comunicación asíncrona) para manejar múltiples ejecuciones concurrentes sin aumentar costo operacional significativamente.
 
La integración con **Microsoft Foundry** permite:
- Orquestación de múltiples modelos de IA
- Gestión centralizada de prompts y modelos personalizados
- Integración con Copilot para análisis contextual
- Governance y auditoría de IA avanzada
 
---
 
## 2. Componentes Azure Recomendados
 
| Componente | Servicio Azure | Propósito |
|------------|---|---|
| **Autenticación y RBAC** | Microsoft Entra ID | Gestiona usuarios, roles (Comprador, Analista, Admin) y permisos |
| **Frontend Web** | Azure App Service (Linux) + Static Web Apps | Interfaz React/Vue para subir archivos y visualizar resultados |
| **API Backend Principal** | Azure App Service (Linux) + FastAPI | Orquesta validación, lógica de negocio y comunicación inter-servicios |
| **Validación de Datos** | Azure Functions (Python) | Función serverless rápida para validar esquema y completitud de Excel |
| **Almacenamiento de Archivos** | Azure Blob Storage | Almacena Excel original, validados, reportes y resultados |
| **Base de Datos Relacional** | Azure SQL Database | Almacena metadata de escenarios, parámetros, corridas, KPIs y auditoria |
| **Cola de Trabajo Asíncrona** | Azure Service Bus (Queue) | Encola trabajos de optimización para procesamiento paralelo |
| **Worker de Optimización** | Azure Container Apps (Jobs) | Ejecuta HiGHS en contenedores, aislado y escalable |
| **Monitoreo y Logs** | Application Insights + Log Analytics | Trazas distribuidas, métricas, alertas y dashboards operacionales |
| **API de Chatbot** | Azure App Service (Linux) + FastAPI | Backend del chatbot, integración con Foundry |
| **Plataforma de IA Generativa** | **Microsoft Foundry** | Orquestación de modelos, gestión de prompts, governance de IA |
| **Búsqueda y RAG** | Azure AI Search + Semantic Kernel | Indexa resultados para retrieval-augmented generation |
| **Secretos y Configuración** | Azure Key Vault | Almacena claves API, connection strings, certificados |
| **Red Virtual** | Azure Virtual Network (VNet) | Aislamiento de red, Private Endpoints para servicios clave |
| **CI/CD** | GitHub Actions + GitHub Repositories | Automatiza builds, tests y deployments |
 
---
 
## 3. Diagrama de Arquitectura de Alto Nivel (Con Microsoft Foundry)
 
```mermaid
graph TB
    subgraph Usuarios["🧑‍💼 Usuarios"]
        Comprador["Comprador<br/>Analista<br/>Admin"]
    end
 
    subgraph Autenticacion["🔐 Autenticación y Autorización"]
        AAD["Microsoft Entra ID<br/>Login, RBAC, MFA"]
    end
 
    subgraph Frontend["🎨 Capa de Presentación"]
        Web["Azure App Service<br/>React Frontend<br/>- Subir Excel<br/>- Validación interactiva<br/>- Visualización de resultados<br/>- Dashboard de KPIs<br/>- Acceso a Chat"]
    end
 
    subgraph BackendPrincipal["⚙️ API Backend Principal"]
        API["Azure App Service<br/>FastAPI Backend<br/>- Orquesta flujos<br/>- Gestiona ciclo de vida<br/>- Expone REST API"]
    end
 
    subgraph Validacion["✅ Validación de Datos"]
        Validator["Azure Functions<br/>Python Validator<br/>- Esquema columnas<br/>- Tipos de datos<br/>- Completitud<br/>- Reglas de negocio"]
    end
 
    subgraph Almacenamiento["💾 Almacenamiento"]
        Blob["Azure Blob Storage<br/>- Excel original<br/>- Validados<br/>- Reportes<br/>- Outputs HiGHS"]
        DB["Azure SQL Database<br/>- Metadata escenarios<br/>- Parámetros<br/>- Corridas<br/>- KPIs<br/>- Auditoria"]
    end
 
    subgraph Procesamiento["⚡ Procesamiento Asíncrono"]
        Queue["Azure Service Bus<br/>Queue<br/>Jobs de optimización"]
        Worker["Azure Container Apps Jobs<br/>HiGHS Optimization Worker<br/>- Lee parámetros<br/>- Ejecuta modelo<br/>- Guarda resultados"]
    end
 
    subgraph Observabilidad["📊 Monitoreo y Observabilidad"]
        Insights["Application Insights<br/>- Logs estructurados<br/>- Métricas<br/>- Trazas distribuidas<br/>- Alertas"]
        LAW["Log Analytics Workspace<br/>- Queries KQL<br/>- Dashboards<br/>- Auditoría"]
    end
 
    subgraph Chatbot["🤖 Chatbot IA con Foundry"]
        ChatAPI["Azure App Service<br/>FastAPI Chatbot API<br/>- Recibe consultas<br/>- Orquesta con Foundry<br/>- Gestiona contexto"]
        Foundry["Microsoft Foundry<br/>- Orchestrator Service<br/>- Model Management<br/>- Prompt Engineering<br/>- Governance"]
        SemanticKernel["Semantic Kernel SDK<br/>Plugins para<br/>Búsqueda y análisis"]
    end
 
    subgraph BusquedaRAG["🔍 Búsqueda y RAG"]
        AISearch["Azure AI Search<br/>Indexa resultados<br/>KPIs y metadata"]
    end
 
    subgraph Seguridad["🔒 Seguridad y Redes"]
        KV["Azure Key Vault<br/>- Secretos API<br/>- Connection Strings<br/>- Certificados"]
        VNet["Azure Virtual Network<br/>- Private Endpoints<br/>- Managed Identity<br/>- Network Security Groups"]
    end
 
    subgraph CICD["🚀 DevOps"]
        GHA["GitHub Actions<br/>- Build<br/>- Test<br/>- Deploy"]
    end
 
    %% Flujo de autenticación
    Comprador -->|Login| AAD
    AAD -->|Token JWT| Web
 
    %% Flujo frontend
    Web -->|REST API| API
 
    %% Flujo de validación
    API -->|1. Recibe Excel<br/>POST /upload| API
    API -->|2. Guarda en Blob| Blob
    API -->|3. Llama validator<br/>POST /validate| Validator
    Validator -->|Lee Excel| Blob
    Validator -->|4. Retorna status| API
 
    %% Flujo de optimización
    API -->|5. Si válido<br/>POST /scenarios| DB
    API -->|6. Encola trabajo<br/>send()| Queue
    Queue -->|7. Dequeue<br/>receive()| Worker
    Worker -->|8. Lee parámetros<br/>from_database()| DB
    Worker -->|9. Lee datos<br/>get_blob()| Blob
    Worker -->|10. Ejecuta HiGHS<br/>solver.solve()| Worker
    Worker -->|11. Guarda resultados<br/>put_blob()| Blob
    Worker -->|12. Actualiza DB<br/>update_scenario()| DB
    Worker -->|Logs y métricas<br/>track_event()| Insights
 
    %% Flujo de resultados
    DB -->|Consulta resultados<br/>GET /scenarios/:id| API
    Blob -->|Descarga reportes<br/>GET /results| API
    API -->|JSON + URLs| Web
    Web -->|Visualiza KPIs<br/>gráficos| Comprador
 
    %% Flujo Chatbot con Foundry
    Web -->|POST /chat| ChatAPI
    ChatAPI -->|1. Contexto escenarios<br/>retrieve()| AISearch
    AISearch -->|Busca en índice| DB
    ChatAPI -->|2. Prepara mensaje<br/>con contexto| ChatAPI
    ChatAPI -->|3. call_orchestrator()<br/>con plugins| Foundry
    Foundry -->|Orquesta modelos<br/>y prompts| Foundry
    SemanticKernel -->|Análisis y transformación| Foundry
    Foundry -->|Respuesta contextual| ChatAPI
    ChatAPI -->|JSON| Web
    Web -->|Conversación| Comprador
 
    %% Seguridad y acceso
    API -->|Get secrets<br/>get_secret()| KV
    Worker -->|Get secrets| KV
    ChatAPI -->|Get secrets| KV
    API -.->|Managed Identity| VNet
    Worker -.->|Managed Identity| VNet
    ChatAPI -.->|Managed Identity| VNet
    Foundry -.->|Managed Identity| KV
 
    %% Monitoreo
    API -->|telemetry| Insights
    Worker -->|telemetry| Insights
    ChatAPI -->|telemetry| Insights
    Validator -->|telemetry| Insights
    Foundry -->|AI Governance Logs| LAW
    Insights -->|Queries/Alerts| LAW
 
    %% CI/CD
    GHA -->|Deploy| Web
    GHA -->|Deploy| API
    GHA -->|Deploy| Worker
    GHA -->|Deploy| ChatAPI
 
    style Comprador fill:#e1f5ff
    style AAD fill:#fff3e0
    style Web fill:#f3e5f5
    style API fill:#e8f5e9
    style Validator fill:#fce4ec
    style Blob fill:#ede7f6
    style DB fill:#e0f2f1
    style Queue fill:#fff9c4
    style Worker fill:#ffccbc
    style Insights fill:#c8e6c9
    style ChatAPI fill:#f1f8e9
    style Foundry fill:#ffebee
    style SemanticKernel fill:#fff8e1
    style AISearch fill:#f0f4c3
    style KV fill:#d7ccc8
    style VNet fill:#b2dfdb
    style GHA fill:#c5cae9
```
 
---
 
## 4. Flujo de Interacción entre Componentes
 
### 4.1 Flujo 1: Carga y Validación de Archivo
 
*(Idéntico a arquitectura anterior)*
 
```
USUARIO
  ↓
  │ (1) Sube archivo Excel
  ↓ POST /api/upload
[FRONTEND WEB]
  ↓
  │ (2) Envía archivo y metadata
  ↓ POST /scenarios/upload
[API BACKEND PRINCIPAL]
  ├─→ (3a) Genera ID escenario, guarda en BD
  │   sql.insert_scenario(name, user_id, status='uploading')
  │
  ├─→ (3b) Guarda Excel en Blob
  │   blob.upload_blob(
  │     container='inputs',
  │     blob_name=f'{scenario_id}/input.xlsx',
  │     data=file_content
  │   )
  │
  ├─→ (4) Llama validador serverless
  │   Function.call('/validate', {
  │     scenario_id,
  │     blob_uri
  │   })
  │
  └─→ [AZURE FUNCTIONS VALIDATOR]
      ├─→ (5) Lee Excel desde Blob
      │   pandas.read_excel(blob_uri)
      │
      ├─→ (6) Valida esquema
      │   validate_columns(df, REQUIRED_COLS)
      │   validate_types(df, TYPE_MAP)
      │   validate_completeness(df)
      │
      ├─→ (7) Almacena Excel limpio
      │   df.to_excel(blob_clean)
      │   blob.upload_blob('validated', ...)
      │
      └─→ (8) Retorna status
          return {
            status: 'valid|invalid',
            errors: [...],
            warnings: [...]
          }
 
  ← (9) API recibe validación
  └─→ (10) Actualiza BD
      sql.update_scenario(
        scenario_id,
        status='validated|error',
        validation_report=report
      )
 
  ← (11) Responde frontend
  └─→ [FRONTEND WEB]
      └─→ Muestra status y errores al usuario
```
 
### 4.2 Flujo 2: Ejecución de Modelo de Optimización
 
*(Idéntico a arquitectura anterior)*
 
*(Ver arquitectura original para detalles completos)*
 
### 4.3 Flujo 3: Consulta al Chatbot (Con Microsoft Foundry)
 
```
USUARIO
  ↓
  │ (1) Escribe pregunta en chat
  │    ej: "¿Cuál fue el costo total en el escenario de ayer?"
  ↓ POST /api/chat
[FRONTEND WEB]
  ↓
  │ (2) Envía mensaje con contexto
  │ POST /chat/message
[API CHATBOT - FastAPI]
  │
  ├─→ (3) Valida autenticación del usuario
  │   user_id = extract_jwt_claims(request.headers['Authorization'])
  │
  ├─→ (4) Prepara contexto de búsqueda
  │   query = {
  │     'user_id': user_id,
  │     'message': "¿Cuál fue el costo total?",
  │     'scenario_ids': user_scenarios,
  │     'limit_recent': 5  # Últimos 5 escenarios
  │   }
  │
  ├─→ (5) Busca en Azure AI Search
  │   search_client.search(
  │     search_text='costo total',
  │     filter=f"user_id eq '{user_id}'",
  │     top=5
  │   )
  │   // Retorna metadata de escenarios + KPIs
  │
  ├─→ (6) Lee KPIs desde BD
  │   kpis = sql.query('''
  │     SELECT scenario_id, run_id, kpis
  │     FROM runs
  │     WHERE scenario_id IN (...)
  │     ORDER BY completed_at DESC
  │     LIMIT 5
  │   ''')
  │
  ├─→ (7) Lee resultados detallados desde Blob
  │   results = blob.download_blob(
  │     path=f'outputs/{recent_scenario_id}/results.json'
  │   )
  │
  ├─→ (8) Prepara payload para Foundry Orchestrator
  │   foundry_request = {
  │     'user_message': "¿Cuál fue el costo total?",
  │     'context': {
  │       'recent_scenarios': kpis,
  │       'latest_results': results,
  │       'user_role': user.role,
  │       'domain': 'supply_chain_optimization'
  │     },
  │     'model_config': {
  │       'model_type': 'reasoning',  # O 'chat', 'analysis'
  │       'temperature': 0.7,
  │       'max_tokens': 500
  │     }
  │   }
  │
  ├─→ (9) Llama Microsoft Foundry Orchestrator
  │   response = foundry_client.call_orchestrator(
  │     orchestrator_name='supply_chain_analyzer',
  │     request=foundry_request,
  │     plugins=[
  │       'semantic_search',      # Busca en documentos
  │       'data_analysis',        # Análisis de KPIs
  │       'comparison_tool'       # Comparar escenarios
  │     ]
  │   )
  │
  │   ┌─→ [MICROSOFT FOUNDRY ORCHESTRATOR]
  │   │   ├─→ (9a) Analiza mensaje con semantic understanding
  │   │   │   intent = analyze_intent(user_message)
  │   │   │
  │   │   ├─→ (9b) Selecciona plugins relevantes
  │   │   │   if 'comparison' in intent:
  │   │   │     activate(comparison_tool)
  │   │   │
  │   │   ├─→ (9c) Ejecuta plugins en secuencia
  │   │   │   results = {}
  │   │   │   for plugin in selected_plugins:
  │   │   │     results[plugin] = plugin.execute(context)
  │   │   │
  │   │   ├─→ (9d) Enriquece contexto con resultados
  │   │   │   enriched_context = context + results
  │   │   │
  │   │   ├─→ (9e) Llama modelo de lenguaje (internamente)
  │   │   │   answer = model.generate(
  │   │   │     system_prompt=domain_prompt,
  │   │   │     context=enriched_context,
  │   │   │     user_message=user_message
  │   │   │   )
  │   │   │
  │   │   └─→ Retorna respuesta con provenance
  │   │       {
  │   │         'answer': 'El costo total fue $XXX',
  │   │         'confidence': 0.95,
  │   │         'sources': ['scenario_123', 'run_456'],
  │   │         'used_plugins': ['data_analysis']
  │   │       }
  │   │
  │   └─→ (10) Recibe respuesta con metadata
  │
  ├─→ (11) Procesa respuesta
  │   answer = response['answer']
  │   sources = response['sources']
  │   used_plugins = response['used_plugins']
  │
  ├─→ (12) Almacena conversación en BD
  │   sql.insert_chat_message(
  │     user_id,
  │     role='user',
  │     content=user_message,
  │     scenario_context=recent_scenario_id
  │   )
  │   sql.insert_chat_message(
  │     user_id,
  │     role='assistant',
  │     content=answer,
  │     used_plugins=used_plugins,
  │     sources=sources
  │   )
  │
  ├─→ (13) Registra telemetría y governance
  │   telemetry.track_event('chat_interaction', {
  │     user_id,
  │     used_plugins: used_plugins,
  │     response_time_ms: elapsed,
  │     model_used: 'foundry_orchestrator'
  │   })
  │   foundry.log_audit({
  │     user_id,
  │     action: 'query_answered',
  │     timestamp: now(),
  │     context_used: sources
  │   })
  │
  └─→ Retorna respuesta
      return {
        answer,
        sources: [...],
        timestamp,
        plugins_used: [...]
      }
 
← (14) Frontend recibe respuesta
  └─→ [FRONTEND WEB]
      └─→ Muestra respuesta del chatbot
      └─→ Muestra badges de plugins usados
      └─→ Usuario puede continuar conversación
```
 
---
 
## 5. Métodos y Funciones Específicas
 
### 5.1 API Backend Principal (FastAPI)
 
*(Idéntico a arquitectura anterior, excepto endpoint de chat)*
 
```python
# ============ Endpoints de Chat con Foundry ============
 
@router.post("/chat/message")
async def chat(
    request: ChatRequest,
    user_id: str = Depends(get_user_from_jwt)
):
    """
    Envía mensaje al chatbot con Microsoft Foundry.
   
    Integración:
    1. Extrae user_id y mensaje
    2. Llama a servicio de chatbot: ChatbotService.process_message()
    3. Foundry orquesta modelos y plugins
    4. Almacena en BD para auditoría
    5. Retorna respuesta con metadata
    """
    response = await chatbot_service.process_message(
        user_id=user_id,
        message=request.message
    )
   
    db.insert_chat_message(
        user_id=user_id,
        role='user',
        content=request.message
    )
    db.insert_chat_message(
        user_id=user_id,
        role='assistant',
        content=response['answer'],
        used_plugins=response.get('used_plugins', []),
        sources=response.get('sources', [])
    )
   
    return response
```
 
### 5.2 Servicio de Chatbot con Microsoft Foundry (FastAPI)
 
```python
import json
import logging
from fastapi import FastAPI, HTTPException, Depends
from pydantic import BaseModel
from typing import List, Dict, Optional
import os
from azure.identity import ManagedIdentityCredential
from azure.search.documents import SearchClient
from openai import AzureOpenAI
import pyodbc
 
logger = logging.getLogger(__name__)
 
app = FastAPI()
 
 
class ChatRequest(BaseModel):
    message: str
    conversation_id: str = None
 
 
class ChatResponse(BaseModel):
    answer: str
    sources: List[dict]
    conversation_id: str
    used_plugins: List[str] = []
    confidence: float = 0.95
 
 
class FoundryClient:
    """
    Cliente para interactuar con Microsoft Foundry Orchestrator.
   
    Microsoft Foundry proporciona:
    - Orchestration de múltiples modelos
    - Plugin architecture para extensibilidad
    - Prompt management y versioning
    - AI Governance y auditoría
    - Model routing inteligente
    """
   
    def __init__(self):
        self.foundry_endpoint = os.environ['FOUNDRY_ENDPOINT']
        self.foundry_key = os.environ['FOUNDRY_KEY']
        self.orchestrator_name = 'supply_chain_optimizer'
       
        # Headers para autenticación
        self.headers = {
            'Authorization': f'Bearer {self.foundry_key}',
            'Content-Type': 'application/json',
            'X-Client-Version': '1.0'
        }
   
   
    def call_orchestrator(
        self,
        user_message: str,
        context: Dict,
        plugins: List[str] = None,
        model_config: Dict = None
    ) -> Dict:
        """
        Llama al Foundry Orchestrator para procesar mensaje con plugins.
       
        Integración:
        - POST {foundry_endpoint}/orchestrators/{orchestrator_name}/invoke
        - Envía mensaje + contexto + configuración de modelo
        - Foundry orquesta plugins y modelos
        - Retorna respuesta con provenance
       
        Parámetros:
        - user_message: La pregunta del usuario
        - context: Datos contextuales (KPIs, escenarios, etc.)
        - plugins: Lista de plugins a activar
          ['semantic_search', 'data_analysis', 'comparison_tool']
        - model_config: Configuración del modelo (temperature, tokens, etc.)
        """
        import requests
       
        if plugins is None:
            plugins = ['semantic_search', 'data_analysis']
       
        if model_config is None:
            model_config = {
                'temperature': 0.7,
                'max_tokens': 500,
                'model_type': 'chat'
            }
       
        payload = {
            'user_message': user_message,
            'context': context,
            'plugins': plugins,
            'model_config': model_config,
            'orchestrator_settings': {
                'enable_caching': True,
                'track_provenance': True,
                'enable_guardrails': True
            }
        }
       
        try:
            response = requests.post(
                f"{self.foundry_endpoint}/orchestrators/{self.orchestrator_name}/invoke",
                json=payload,
                headers=self.headers,
                timeout=30
            )
            response.raise_for_status()
           
            result = response.json()
            logger.info(
                f"Foundry respuesta: status={response.status_code}, "
                f"plugins_used={result.get('used_plugins', [])}"
            )
           
            return result
           
        except requests.exceptions.RequestException as e:
            logger.error(f"Error llamando Foundry: {str(e)}")
            raise
 
 
class ChatbotService:
    """
    Servicio que integra búsqueda (RAG) con Microsoft Foundry.
    """
   
    def __init__(self):
        self.search_endpoint = os.environ['SEARCH_ENDPOINT']
        self.search_key = os.environ['SEARCH_KEY']
        self.db_conn = os.environ['DATABASE_CONNECTION_STRING']
        self.foundry_client = FoundryClient()
       
        # Cliente de búsqueda
        self.search_client = SearchClient(
            endpoint=self.search_endpoint,
            index_name='optimization-results',
            credential=ManagedIdentityCredential()
        )
   
   
    def retrieve_context(
        self,
        user_id: str,
        query: str,
        limit: int = 5
    ) -> dict:
        """
        Busca escenarios y resultados relevantes.
       
        Integración:
        - Busca en Azure AI Search
        - Filtra por user_id
        - Retorna metadata de KPIs y resultados
        - Datos enriquecidos desde BD
        """
        results = self.search_client.search(
            search_text=query,
            filter=f"user_id eq '{user_id}'",
            top=limit,
            select=['scenario_id', 'run_id', 'kpis', 'created_at']
        )
       
        documents = []
        for result in results:
            documents.append(result)
       
        # Complementa con datos de BD
        context_data = self._get_detailed_results(
            user_id,
            [doc['scenario_id'] for doc in documents]
        )
       
        return {
            'search_results': documents,
            'detailed_scenarios': context_data
        }
   
   
    def _get_detailed_results(
        self,
        user_id: str,
        scenario_ids: List[str]
    ) -> dict:
        """
        Obtiene detalles de escenarios desde BD.
       
        Integración:
        - SELECT * FROM runs WHERE scenario_id IN (...)
        - Retorna KPIs completos y metadata
        """
        conn = pyodbc.connect(self.db_conn)
        cursor = conn.cursor()
       
        placeholders = ','.join(['?' for _ in scenario_ids])
        query = f'''
            SELECT scenario_id, run_id, model_type, kpis, completed_at
            FROM runs
            WHERE scenario_id IN ({placeholders})
            AND user_id = ?
            ORDER BY completed_at DESC
        '''
       
        cursor.execute(query, *scenario_ids, user_id)
        rows = cursor.fetchall()
       
        results = []
        for row in rows:
            results.append({
                'scenario_id': row[0],
                'run_id': row[1],
                'model_type': row[2],
                'kpis': json.loads(row[3]),
                'completed_at': row[4].isoformat()
            })
       
        cursor.close()
        conn.close()
       
        return results
   
   
    def analyze_intent(self, message: str) -> Dict:
        """
        Analiza la intención del mensaje para seleccionar plugins.
       
        Retorna:
        {
            'intent': 'query|comparison|analysis|summary',
            'domain': 'cost|time|performance',
            'suggested_plugins': [...]
        }
        """
        # Palabras clave por intención
        intent_keywords = {
            'comparison': ['comparar', 'diferencia', 'vs', 'mejor', 'peor'],
            'analysis': ['analizar', 'por qué', 'causa', 'factor'],
            'summary': ['resumen', 'total', 'general', 'promedio'],
            'query': ['cuál', 'cuánto', 'dónde', 'cuándo']
        }
       
        message_lower = message.lower()
        detected_intent = 'query'
        confidence = 0.5
       
        for intent, keywords in intent_keywords.items():
            for keyword in keywords:
                if keyword in message_lower:
                    detected_intent = intent
                    confidence = 0.9
                    break
       
        # Mapeo de intención a plugins
        plugin_mapping = {
            'comparison': ['semantic_search', 'comparison_tool', 'data_analysis'],
            'analysis': ['data_analysis', 'semantic_search'],
            'summary': ['data_analysis'],
            'query': ['semantic_search']
        }
       
        return {
            'intent': detected_intent,
            'confidence': confidence,
            'suggested_plugins': plugin_mapping.get(detected_intent, ['semantic_search'])
        }
   
   
    async def process_message(
        self,
        user_id: str,
        message: str,
        conversation_id: str = None
    ) -> dict:
        """
        Procesa mensaje del usuario con Foundry Orchestrator.
       
        Flujo:
        1. Analiza intención del mensaje
        2. Busca contexto (retrieve_context)
        3. Selecciona plugins basado en intención
        4. Llama Foundry Orchestrator
        5. Almacena en BD
        6. Retorna respuesta
        """
        logger.info(f"Procesando mensaje de {user_id}: {message[:50]}...")
       
        # Paso 1: Analizar intención
        intent_analysis = self.analyze_intent(message)
        selected_plugins = intent_analysis['suggested_plugins']
       
        # Paso 2: Buscar contexto
        context_search = self.retrieve_context(user_id, message)
       
        # Paso 3: Preparar contexto enriquecido
        foundry_context = {
            'user_role': self._get_user_role(user_id),
            'recent_scenarios': context_search['detailed_scenarios'],
            'search_results': context_search['search_results'],
            'domain': 'supply_chain_optimization',
            'language': 'es'
        }
       
        # Paso 4: Llamar Foundry Orchestrator
        foundry_response = self.foundry_client.call_orchestrator(
            user_message=message,
            context=foundry_context,
            plugins=selected_plugins,
            model_config={
                'temperature': 0.7,
                'max_tokens': 500,
                'model_type': 'reasoning'  # Foundry soporta 'chat', 'reasoning', 'analysis'
            }
        )
       
        # Paso 5: Extraer respuesta
        answer = foundry_response.get('answer', 'No se pudo generar respuesta')
        used_plugins = foundry_response.get('used_plugins', selected_plugins)
        confidence = foundry_response.get('confidence', 0.9)
       
        # Paso 6: Almacenar
        conn = pyodbc.connect(self.db_conn)
        cursor = conn.cursor()
       
        cursor.execute('''
            INSERT INTO chat_messages
            (user_id, role, content, conversation_id, used_plugins, detected_intent)
            VALUES (?, ?, ?, ?, ?, ?)
        ''', (
            user_id,
            'user',
            message,
            conversation_id or 'default',
            json.dumps(selected_plugins),
            intent_analysis['intent']
        ))
       
        cursor.execute('''
            INSERT INTO chat_messages
            (user_id, role, content, conversation_id, used_plugins)
            VALUES (?, ?, ?, ?, ?)
        ''', (
            user_id,
            'assistant',
            answer,
            conversation_id or 'default',
            json.dumps(used_plugins)
        ))
       
        conn.commit()
        cursor.close()
        conn.close()
       
        logger.info(
            f"Respuesta generada con plugins: {used_plugins}, "
            f"confianza: {confidence}"
        )
       
        return {
            'answer': answer,
            'sources': context_search['search_results'],
            'conversation_id': conversation_id or 'default',
            'used_plugins': used_plugins,
            'confidence': confidence,
            'detected_intent': intent_analysis['intent']
        }
   
   
    def _get_user_role(self, user_id: str) -> str:
        """Obtiene el rol del usuario desde BD."""
        conn = pyodbc.connect(self.db_conn)
        cursor = conn.cursor()
        cursor.execute('SELECT role FROM users WHERE id = ?', (user_id,))
        row = cursor.fetchone()
        cursor.close()
        conn.close()
        return row[0] if row else 'Comprador'
 
 
chatbot_service = ChatbotService()
 
 
@app.post("/chat/message", response_model=ChatResponse)
async def chat_endpoint(request: ChatRequest):
    """
    Endpoint de chat integrado con Microsoft Foundry.
   
    Integración:
    - Recibe mensaje desde frontend
    - Llama a ChatbotService.process_message()
    - Foundry orquesta plugins y modelos
    - Retorna respuesta con metadata y plugins usados
    """
    try:
        response = await chatbot_service.process_message(
            user_id=request.user_id,  # Extraído del JWT
            message=request.message,
            conversation_id=request.conversation_id
        )
        return ChatResponse(**response)
   
    except Exception as e:
        logger.error(f"Error en chat: {str(e)}")
        raise HTTPException(status_code=500, detail=str(e))
```
 
---
 
## 6. Microsoft Foundry: Configuración y Orquestadores
 
### 6.1 Definición de Orquestador Personalizado
 
```python
# foundry/orchestrators/supply_chain_optimizer.py
 
from semantic_kernel.functions.kernel_function import KernelFunction
from semantic_kernel.orchestration.sk_function_base import SKFunctionBase
from semantic_kernel.connectors.ai.open_ai import AzureOpenAI
from typing import Dict, List
 
class SupplyChainOptimizationOrchestrator:
    """
    Orquestador personalizado para análisis de optimización de compras.
   
    Define:
    - Plugins disponibles
    - Flujo de ejecución
    - Prompts personalizados por dominio
    - Guardrails
    """
   
    def __init__(self, foundry_config: Dict):
        self.foundry = foundry_config
        self.plugins = self._initialize_plugins()
        self.domain_prompts = self._load_domain_prompts()
   
   
    def _initialize_plugins(self) -> Dict:
        """Inicializa plugins disponibles."""
        return {
            'semantic_search': SemanticSearchPlugin(
                search_endpoint=self.foundry['search_endpoint']
            ),
            'data_analysis': DataAnalysisPlugin(
                db_connection=self.foundry['db_connection']
            ),
            'comparison_tool': ComparisonPlugin(
                blob_storage=self.foundry['blob_connection']
            )
        }
   
   
    def _load_domain_prompts(self) -> Dict:
        """Carga prompts personalizados para dominio de compras."""
        return {
            'system': '''
Eres un analista experto en optimización de cadena de suministro
y adjudicación de compras. Tu objetivo es ayudar a usuarios
a entender resultados de modelos de optimización complejos.
 
Características:
- Sé conciso y usa datos concretos
- Explica en términos simples sin jerga técnica
- Cuando no tengas datos suficientes, indícalo
- Proporciona insights accionables
 
Contexto del dominio:
- El usuario trabaja en procesos de compra y adjudicación
- Los resultados son optimizaciones de costo/tiempo/servicio
- La precisión es crítica para decisiones
            ''',
            'analysis': '''
Analiza los datos de optimización proporcionados.
Extrae insights clave, identifica patterns, y proporciona recomendaciones.
''',
            'comparison': '''
Compara dos o más escenarios de optimización.
Destaca diferencias principales en costo, tiempo y proveedores.
''',
            'summary': '''
Proporciona un resumen ejecutivo de los resultados de optimización.
Incluye KPIs principales y decisiones clave.
'''
        }
   
   
    def orchestrate(
        self,
        user_message: str,
        context: Dict,
        selected_plugins: List[str]
    ) -> Dict:
        """
        Orquesta la ejecución de plugins y generación de respuesta.
       
        Pasos:
        1. Analiza intención
        2. Ejecuta plugins en secuencia
        3. Enriquece contexto con resultados
        4. Genera respuesta con modelo
        5. Retorna con provenance
        """
       
        # Paso 1: Ejecutar plugins en secuencia
        plugin_results = {}
        for plugin_name in selected_plugins:
            if plugin_name in self.plugins:
                try:
                    plugin_results[plugin_name] = self.plugins[plugin_name].execute(
                        message=user_message,
                        context=context
                    )
                except Exception as e:
                    logger.error(f"Error en plugin {plugin_name}: {str(e)}")
                    plugin_results[plugin_name] = {'error': str(e)}
       
        # Paso 2: Enriquecer contexto
        enriched_context = {
            **context,
            'plugin_results': plugin_results
        }
       
        # Paso 3: Generar respuesta
        response = self._generate_response(
            user_message,
            enriched_context,
            selected_plugins
        )
       
        return {
            'answer': response,
            'used_plugins': selected_plugins,
            'plugin_results': plugin_results,
            'confidence': 0.95
        }
   
   
    def _generate_response(
        self,
        user_message: str,
        context: Dict,
        plugins_used: List[str]
    ) -> str:
        """Genera respuesta usando modelo Foundry."""
        # Foundry internamente selecciona el mejor modelo
        # basado en configuración y availability
       
        system_prompt = self.domain_prompts['system']
       
        context_str = self._serialize_context(context)
       
        # Construcción de messages para modelo
        messages = [
            {
                'role': 'system',
                'content': system_prompt
            },
            {
                'role': 'system',
                'content': f"Contexto:\n{context_str}"
            },
            {
                'role': 'user',
                'content': user_message
            }
        ]
       
        # Llamada a modelo Foundry
        # (Foundry abstrae la selección de modelo)
        response = self.foundry['model_client'].generate(
            messages=messages,
            temperature=0.7,
            max_tokens=500
        )
       
        return response
   
   
    def _serialize_context(self, context: Dict) -> str:
        """Serializa contexto para incluir en prompt."""
        return json.dumps(context, indent=2, default=str)
 
 
# ============ Plugins para Orquestador ============
 
class SemanticSearchPlugin:
    """Plugin de búsqueda semántica."""
   
    def __init__(self, search_endpoint: str):
        self.search_endpoint = search_endpoint
   
    def execute(self, message: str, context: Dict) -> Dict:
        """Ejecuta búsqueda semántica."""
        # Implementación con Azure AI Search
        # Retorna documentos relevantes
        return {
            'relevant_documents': [...],
            'search_confidence': 0.85
        }
 
 
class DataAnalysisPlugin:
    """Plugin de análisis de datos."""
   
    def __init__(self, db_connection: str):
        self.db_connection = db_connection
   
    def execute(self, message: str, context: Dict) -> Dict:
        """Analiza datos de BD."""
        # Queries inteligentes a BD
        # Cálculos de KPIs
        # Detección de anomalías
        return {
            'analysis_results': {...},
            'key_metrics': {...}
        }
 
 
class ComparisonPlugin:
    """Plugin de comparación de escenarios."""
   
    def __init__(self, blob_storage: str):
        self.blob_storage = blob_storage
   
    def execute(self, message: str, context: Dict) -> Dict:
        """Compara escenarios."""
        # Lee múltiples resultados desde Blob
        # Calcula deltas
        # Identifica trade-offs
        return {
            'comparison': {...},
            'trade_offs': [...]
        }
```
 
### 6.2 Configuración en appsettings.json
 
```json
{
  "Foundry": {
    "Endpoint": "https://YOUR-FOUNDRY-INSTANCE.cognitiveservices.azure.com",
    "Key": "${FOUNDRY_KEY}",
    "OrchestratorName": "supply_chain_optimizer",
    "Orchestrators": [
      {
        "Name": "supply_chain_optimizer",
        "Type": "SupplyChainOptimizationOrchestrator",
        "Plugins": [
          "semantic_search",
          "data_analysis",
          "comparison_tool"
        ],
        "ModelConfig": {
          "ModelType": "reasoning",
          "Temperature": 0.7,
          "MaxTokens": 500
        }
      }
    ],
    "Plugins": [
      {
        "Name": "semantic_search",
        "Type": "SemanticSearchPlugin",
        "Config": {
          "SearchEndpoint": "https://search.azure.com",
          "IndexName": "optimization-results"
        }
      },
      {
        "Name": "data_analysis",
        "Type": "DataAnalysisPlugin",
        "Config": {
          "DatabaseConnection": "${DATABASE_CONNECTION_STRING}"
        }
      },
      {
        "Name": "comparison_tool",
        "Type": "ComparisonPlugin",
        "Config": {
          "BlobStorage": "${STORAGE_CONNECTION_STRING}"
        }
      }
    ],
    "Governance": {
      "EnableAuditLog": true,
      "EnableGuardrails": true,
      "TrackProvenance": true,
      "CostTracking": true
    }
  }
}
```
 
---
 
## 7. Seguridad y Redes
 
*(Idéntico a arquitectura anterior)*
 
**Componentes:**
- Microsoft Entra ID para autenticación
- JWT para autorización de APIs
- RBAC para control granular
- Private Endpoints para servicios Azure
- Foundry Governance para auditoría de IA
 
---
 
## 8. Observabilidad
 
### 8.1 Logging y Trazas
 
**Application Insights + Foundry Governance:**
 
```python
from applicationinsights import TelemetryClient
 
client = TelemetryClient(instrumentation_key)
 
# Registrar evento de chat
client.track_event('chatbot_interaction', {
    'user_id': user_id,
    'plugins_used': ['semantic_search', 'data_analysis'],
    'intent': 'comparison',
    'response_time_ms': elapsed
})
 
# Registrar métricas de Foundry
client.track_metric('foundry_model_latency_ms', model_latency)
client.track_metric('plugins_execution_time_ms', plugins_time)
 
# Logs de auditoría de IA
foundry_audit = {
    'timestamp': datetime.utcnow(),
    'user_id': user_id,
    'action': 'query_answered',
    'plugins_used': [...],
    'context_sources': [...],
    'model_used': 'foundry_orchestrator',
    'governance_flags': {}
}
```
 
### 8.2 Alertas Foundry
 
```
- Detección de prompt injection
- Uso de datos sensibles en respuestas
- Anomalías en patrones de uso
- Degradación de calidad de respuestas
- Desviaciones de política
```
 
---
 
## 9. Estimación de Costos Mensuales (Con Foundry)
 
**Supuestos:**
- 500 usuarios activos
- 2,000 optimizaciones/mes
- 10 GB datos almacenados
- Chatbot: 1,000 conversaciones/mes
 
| Servicio | Cantidad | Costo/Mes |
|----------|----------|-----------|
| App Service (B2) | 3 instancias | $300 |
| Azure Functions | 5M invocaciones | $100 |
| Container Apps Jobs | 2,000 jobs × 5 min | $80 |
| SQL Database (Standard) | 100 DTU | $150 |
| Blob Storage | 10 GB, 50K transacciones | $25 |
| Key Vault | Secretos + operations | $30 |
| Application Insights | Data ingestion 500 GB | $200 |
| AI Search | S1 (1 réplica) | $250 |
| **Microsoft Foundry** | Orchestrator + Plugins | **$400-600** |
| VNet / Private Endpoints | 5 PE | $50 |
| **TOTAL** | | **$1,585-1,785/mes** |
 
**Ventajas de Foundry vs OpenAI:**
- ✅ Governance y auditoría integrada
- ✅ Multi-model orchestration (no bloqueado a un modelo)
- ✅ Plugin ecosystem más rico
- ✅ Integración directa con Copilot
- ✅ Mejor soporte para casos empresariales
- ❌ Costo ligeramente superior
- ❌ Fewer pre-built models vs OpenAI
 
---
 
## 10. Ventajas de Microsoft Foundry vs Azure OpenAI Service
 
| Aspecto | Foundry | OpenAI Service |
|--------|---------|---|
| **Orquestación** | Multi-model orchestration integrada | Single model per call |
| **Plugins/Extensions** | Plugin architecture flexible | Limited via fine-tuning |
| **Governance** | Auditoría de IA, compliance built-in | Requiere logging manual |
| **Integración Copilot** | Nativa | Integración manual |
| **Model Selection** | Automática según contexto | Manual |
| **Cost Tracking** | Por-plugin, detallado | Por-token |
| **Prompt Versioning** | Integrado | Requiere herramientas externas |
| **Semantic Kernel** | Soporte nativo | Requiere abstracción |
| **Enterprise Support** | Dedicado | Soporte general |
 
---
 
## 11. Riesgos y Consideraciones
 
| Riesgo | Impacto | Mitigación |
|--------|---------|-----------|
| Latencia de Foundry | Medio | Caché de resultados, async processing |
| Cambios en API Foundry | Bajo | Abstracción en servicio de chatbot |
| Governance complexity | Bajo | Documentación clara de policies |
| Costo adicional Foundry | Medio | Optimizar plugins, batch processing |
 
---
 
## 12. Próximos Pasos
 
### Fase 1: MVP con Foundry (2-3 semanas)
- [ ] Configurar Microsoft Foundry en Azure
- [ ] Crear orquestador personalizado
- [ ] Implementar plugins básicos
- [ ] Conectar con chatbot API
 
### Fase 2: Governance (1 semana)
- [ ] Configurar auditoría de IA
- [ ] Implementar guardrails
- [ ] Dashboard de governance
 
### Fase 3: Optimización (1 semana)
- [ ] Fine-tuning de prompts
- [ ] Caché de respuestas
- [ ] A/B testing de modelos
 
### Fase 4: Producción (1 semana)
- [ ] Testing de carga
- [ ] Documentación
- [ ] Capacitación
 
---
 
**Fin del documento**
 