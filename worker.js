export default {
  async fetch(request, env) {
    if (!env.PASSWORD || request.headers.get("Authorization") !== "Bearer " + env.PASSWORD) {
      return new Response("Not allowed", { status: 401 });
    }
    if (request.method !== "POST") {
      return new Response("Send a POST request", { status: 405 });
    }
    try {
      const { messages } = await request.json();
      const result = await env.AI.run("@cf/meta/llama-3.3-70b-instruct-fp8-fast", {
        messages,
        max_tokens: 1024,
      });
      const text = result.response ?? result.choices?.[0]?.message?.content;
      return Response.json({ choices: [{ message: { role: "assistant", content: String(text) } }] });
    } catch (error) {
      return new Response("AI error: " + error.message, { status: 500 });
    }
  },
};
