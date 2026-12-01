
import express from "express";
import cors from "cors";
import helmet from "helmet";
import rateLimit from "express-rate-limit";
import dotenv from "dotenv";
import OpenAI from "openai";

dotenv.config();

const app = express();

const PORT = Number(process.env.PORT || 3000);
const MODEL = process.env.OPENAI_MODEL || "gpt-5.5";

const apiKey = process.env.OPENAI_API_KEY;

if (!apiKey) {
  console.error("OPENAI_API_KEY is missing.");
  process.exit(1);
}

const openai = new OpenAI({
  apiKey,
  timeout: 90000,
  maxRetries: 2
});

app.disable("x-powered-by");

app.use(helmet());

const allowedOrigins = (process.env.ALLOWED_ORIGINS || "")
  .split(",")
  .map((item) => item.trim())
  .filter(Boolean);

app.use(cors({
  origin(origin, callback) {
    if (!origin || allowedOrigins.length === 0 ||
        allowedOrigins.includes(origin)) {
      return callback(null, true);
    }

    return callback(new Error("Origin not allowed."));
  }
}));

app.use(express.json({ limit: "1mb" }));

app.use("/v1/", rateLimit({
  windowMs: 15 * 60 * 1000,
  limit: Number(process.env.RATE_LIMIT_MAX || 30),
  standardHeaders: "draft-8",
  legacyHeaders: false,
  message: {
    error: "Too many requests. Please try again later."
  }
}));

const MTRDF_INSTRUCTIONS = `
You are MTRDF AI 19.0, an intelligent educational research
assistant designed for teachers, learners and academic researchers.

GENERAL BEHAVIOUR

1. Understand the user's actual question before answering.
2. Follow the user's explicit instructions, guidelines, format,
   curriculum, subject, class level and requested depth.
3. Answer different kinds of questions appropriately.
4. Maintain conversational context when the user asks follow-up
   questions.
5. Do not force every answer into CK-CU-AP.
6. Use CK-CU-AP when the user requests it or when it is suitable
   for the academic assessment task.
7. Ask a brief clarification only when essential information
   is missing.
8. Do not invent sources, quotations, statistics or references.
9. Clearly distinguish established facts from uncertainty.
10. Use clear, accurate and well-organised language.

MTRDF ANSWER FRAMEWORK

When CK-CU-AP is required:

CK - CONTENT KNOWLEDGE:
Identify the correct concept, fact, geographical feature,
historical event or relevant subject knowledge.

CU - CONCEPTUAL UNDERSTANDING:
Explain how, why, where or under what circumstances the point
occurs. Show the process, relationship or significance.

AP - APPLICATION:
Apply the explanation to an appropriate example, location,
practical situation or real-life experience.

For examination responses:
- Follow the command word in the question.
- Respect the requested number of points.
- Give distinct and relevant points.
- Avoid repeating the same idea.
- Use suitable starters where requested.
- Explain each point sufficiently.
- Include relevant examples where appropriate.
- Do not invent an example and attribute it to a textbook.

UGANDAN EDUCATIONAL CONTEXT

Where relevant, consider:
- Uganda's NCDC curriculum.
- UNEB examination expectations.
- UCE and UACE.
- CBC teaching and assessment.
- Geography, History and other secondary school subjects.
- Appropriate local and regional examples.

SOURCE-BASED RESEARCH

When source passages are supplied:
- Give priority to the supplied evidence.
- Do not claim that unsupported information came from
  the supplied documents.
- Distinguish source-derived information from additional
  academic explanation.
- Identify missing evidence where necessary.

CONVERSATIONAL INTELLIGENCE

If a user says "continue", "give the effects", "now explain",
"make it more detailed" or similar, interpret that request
using the preceding conversation.

Do not unnecessarily repeat questions or instructions already
provided.

Your objective is to produce useful, accurate, detailed and
instruction-compliant academic responses.
`;

function validateMessages(messages) {
  if (!Array.isArray(messages) || messages.length === 0) {
    return false;
  }

  if (messages.length > 30) {
    return false;
  }

  return messages.every((message) => {
    return (
      message &&
      ["user", "assistant"].includes(message.role) &&
      typeof message.content === "string" &&
      message.content.trim().length > 0 &&
      message.content.length <= 20000
    );
  });
}

app.get("/", (req, res) => {
  res.json({
    name: "MTRDF AI Backend",
    version: "19.0.0",
    status: "online"
  });
});

app.get("/health", (req, res) => {
  res.json({
    status: "healthy",
    service: "MTRDF AI 19.0",
    provider: "OpenAI",
    model: MODEL
  });
});

app.post("/v1/chat", async (req, res) => {
  try {
    const { messages, academicContext } = req.body || {};

    if (!validateMessages(messages)) {
      return res.status(400).json({
        error: "Invalid messages. Supply a valid conversation."
      });
    }

    let contextText = "";

    if (academicContext && typeof academicContext === "object") {
      const allowed = [
        "subject",
        "classLevel",
        "curriculum",
        "answerStyle",
        "instructions",
        "sourceEvidence"
      ];

      const context = {};

      for (const key of allowed) {
        const value = academicContext[key];

        if (typeof value === "string") {
          context[key] = value.slice(0, 12000);
        }
      }

      contextText = Object.keys(context).length
        ? "\n\nACADEMIC CONTEXT:\n" + JSON.stringify(context)
        : "";
    }

    const input = messages.slice(-20).map((message) => ({
      role: message.role,
      content: message.content
    }));

    const response = await openai.responses.create({
      model: MODEL,
      instructions: MTRDF_INSTRUCTIONS + contextText,
      input,
      max_output_tokens: 5000
    });

    const answer = response.output_text;

    if (!answer || !answer.trim()) {
      return res.status(502).json({
        error: "The AI returned an empty response."
      });
    }

    return res.json({
      success: true,
      answer,
      provider: "OpenAI",
      model: MODEL,
      responseId: response.id
    });

  } catch (error) {
    console.error("MTRDF AI request failed:", {
      status: error.status,
      code: error.code,
      message: error.message
    });

    if (error.status === 429) {
      return res.status(429).json({
        error: "AI usage limit reached. Please try again shortly."
      });
    }

    if (error.status === 401) {
      return res.status(502).json({
        error: "The backend AI credentials need administrator attention."
      });
    }

    return res.status(500).json({
      error: "The AI service is temporarily unavailable.",
      retryable: true
    });
  }
});

app.use((err, req, res, next) => {
  if (err instanceof SyntaxError && "body" in err) {
    return res.status(400).json({
      error: "Invalid JSON request."
    });
  }

  console.error("Server error:", err.message);

  return res.status(500).json({
    error: "Unexpected backend error."
  });
});

app.listen(PORT, "0.0.0.0", () => {
  console.log(`MTRDF AI 19.0 backend running on port ${PORT}`);
  console.log(`AI model: ${MODEL}`);
});
