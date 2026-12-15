# Architecture

## Services and what is public

```mermaid
flowchart LR
    farmer([Farmer's browser])

    subgraph render["Render free web service: one container"]
        direction LR
        fe["Frontend<br/>Gradio · 0.0.0.0:$PORT<br/>(the only public port)"]
        be["Backend<br/>FastAPI · 127.0.0.1:8000"]
        fs["FieldSat MCP server<br/>FastMCP · 127.0.0.1:8001"]
        fe -- "HTTP /chat, /feedback" --> be
        be -- "MCP over HTTP" --> fs
    end

    farmer -- "HTTPS" --> fe
    be -- "chat, embeddings, moderation" --> openai[(OpenAI)]
    be -- "vectors + rerank" --> pinecone[(Pinecone<br/>index fieldoracle)]
    be -- "traces + scores" --> langfuse[(Langfuse)]
    fs -- "satellite NDVI" --> copernicus[(Copernicus)]
    fs -- "weather" --> meteo[(Open-Meteo)]
```

With Docker Compose (local), the same three services run as three containers, and only the frontend's port 7860 is published. On Render they run as three processes in one container. Backend and FieldSat listen on `127.0.0.1` only, so the internet can reach the frontend alone. See [deployment.md](deployment.md).

## One chat turn, with the two extensions

```mermaid
flowchart TD
    msg["POST /chat<br/>message, user_id, thread_id"] --> pdr

    subgraph orch["Orchestrator middleware (in order)"]
        pdr["Case 3 · PersonalDataRedaction<br/>NIC + phone → [REDACTED_NIC] / [REDACTED_PHONE]"]
        pic{"Case 3 · PromptInjectionCheck<br/>direct attack?"}
        mod{"InputModeration"}
        lim["Phone PII · model/tool call limits"]
        ask{"Case 5 · AskFirst<br/>classify → field / problem missing?"}
        rtf["remember_the_farm<br/>saved farm + requirements in the prompt"]
        pdr --> pic
        pic -- no --> mod
        mod -- ok --> lim --> ask
        ask -- "nothing missing<br/>(or 2 questions already asked)" --> rtf
    end

    pic -- yes --> refuse["Fixed refusal<br/>no model call"]
    mod -- flagged --> blocked["Blocked message"]
    ask -- "missing, < 2 asked" --> q["One clarifying question<br/>status = needs_clarification<br/>asking_for = field | problem"]

    rtf --> o["Orchestrator agent<br/>save_requirements, routing"]
    o --> w["Weather Agent"] --> fsat[(FieldSat)]
    o --> f["Farm Context Agent"] --> fsat
    o --> k["FieldOracle (Knowledge)"]
    k --> fence["Case 3 · DocumentFence<br/>strips instruction-like lines"] --> pc[(Pinecone)]
    o --> a["Advisory Agent<br/>+ dose range check"]
    w & f & k & a --> ans["Answer + tools_called, requirements,<br/>findings, guardrails, status, trace_id"]
    ans --> red["Case 3 · reply redacted again"] --> out([Response to the frontend])
```

## State that flows through a turn
| State | Where it lives | Who writes it |
|---|---|---|
| Messages of the conversation | LangGraph checkpointer (`InMemorySaver`), keyed by `thread_id` | Every turn. Case 3 replaces the raw message with its redacted copy before it is saved. |
| `requirements` (field, crop, question type…) | Graph state | The orchestrator's `save_requirements` tool |
| Specialist `findings` | Graph state | Each specialist's report, read by the Advisory Agent |
| `clarification`, `stop_asking` | Graph state | Case 5 `AskFirst` |
| The farmer's saved farm | LangGraph store, namespace `("farmers", user_id)`, key `farm` | Read by `remember_the_farm` and by AskFirst to know the field |
| `guardrails` fired this turn | Response + Langfuse scores | Every guardrail, including `personal_data_redacted`, `prompt_injection` and `document_injection` |
