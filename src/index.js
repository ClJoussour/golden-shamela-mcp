/**
 * Golden Shamela MCP Server لـ Antigravity
 * يقرأ مباشرة من قواعد بيانات المكتبة الشاملة الذهبية (Access .mdb) باستخدام PowerShell 32-bit
 */

import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { z } from "zod";
import { execFile } from "node:child_process";
import { promisify } from "node:util";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const execFileAsync = promisify(execFile);
const __dirname = dirname(fileURLToPath(import.meta.url));
const queryScriptPath = join(__dirname, "query.ps1");

// ─────────────────────────────────────────────
// تفاصيل تشغيل الاستعلامات عبر PowerShell
// ─────────────────────────────────────────────
async function runQuery(action, params = {}) {
  const args = [
    "-ExecutionPolicy", "Bypass",
    "-File", queryScriptPath,
    "-Action", action
  ];
  if (params.query) args.push("-Query", params.query);
  if (params.book_id != null) args.push("-BookId", params.book_id.toString());
  if (params.page_id != null) args.push("-PageId", params.page_id.toString());
  if (params.category != null) args.push("-Category", params.category.toString());
  if (params.limit != null) args.push("-Limit", params.limit.toString());

  const options = {
    maxBuffer: 15 * 1024 * 1024, // 15MB لتفادي مشاكل الحجم عند قراءة الكتب الكبيرة
    env: {
      ...process.env,
      GOLDEN_SHAMELA_ROOT: process.env.GOLDEN_SHAMELA_ROOT || "D:\\GoldenShamela_v2\\golden shamela"
    }
  };

  try {
    const { stdout } = await execFileAsync("powershell.exe", args, options);
    const trimmed = stdout.trim();
    if (!trimmed) {
      throw new Error("لم ترجع أداة الاستعلام أي بيانات.");
    }
    const result = JSON.parse(trimmed);
    if (result && result.error) {
      throw new Error(result.error);
    }
    return result;
  } catch (err) {
    throw new Error(`خطأ أثناء معالجة الاستعلام: ${err.message}`);
  }
}

function textResult(text) { return { content: [{ type: "text", text }] }; }
function errorResult(msg) { return { content: [{ type: "text", text: `❌ خطأ في المكتبة الذهبية: ${msg}` }], isError: true }; }

// ─────────────────────────────────────────────
// بناء خادم MCP الشاملة الذهبية
// ─────────────────────────────────────────────
const server = new McpServer(
  { name: "golden-shamela", version: "1.0.0" },
  { capabilities: { tools: {} } }
);

// ════════════════════════════════════════════════
//  1. golden_search_books
// ════════════════════════════════════════════════
server.registerTool("golden_search_books", {
  title: "البحث في فهرس الكتب الشاملة الذهبية",
  description: "يبحث في أسماء الكتب وأسماء المؤلفين في الفهرس العام للمكتبة الشاملة الذهبية.",
  inputSchema: z.object({
    query: z.string().describe("نص البحث باللغة العربية (اسم الكتاب أو اسم المؤلف)"),
    limit: z.number().int().min(1).max(100).default(20),
    category: z.string().optional().describe("تصفية النتائج حسب اسم أو رقم التصنيف (مثال: 'العقيدة')"),
  }),
}, async ({ query, limit = 20, category }) => {
  try {
    const rows = await runQuery("SearchBooks", { query, limit, category });
    if (!rows || !rows.length) return textResult(`لا توجد نتائج للبحث عن: "${query}" في المكتبة الشاملة الذهبية.`);

    return textResult(
      `## نتائج البحث في الشاملة الذهبية عن: "${query}" (${rows.length} نتيجة)\n\n` +
      rows.map(r =>
        `### ${r.book_name}\n` +
        `- **المعرّف (Book ID):** ${r.book_id}\n` +
        `- **المؤلف:** ${r.author_name ?? "غير معروف"}\n` +
        `- **التصنيف:** ${r.category_name ?? "-"}`
      ).join("\n\n")
    );
  } catch (e) { return errorResult(e.message); }
});

// ════════════════════════════════════════════════
//  2. golden_list_categories
// ════════════════════════════════════════════════
server.registerTool("golden_list_categories", {
  title: "قائمة تصنيفات الشاملة الذهبية",
  description: "يعرض تصنيفات الكتب المتوفرة في الشاملة الذهبية.",
  inputSchema: z.object({}),
}, async () => {
  try {
    const rows = await runQuery("ListCategories");
    return textResult(
      `## تصنيفات المكتبة الشاملة الذهبية (${rows.length} تصنيف)\n\n` +
      `| معرّف التصنيف | اسم التصنيف |\n` +
      `|---------------|-------------|\n` +
      rows.map(r => `| ${r.category_id} | **${r.category_name}** |`).join("\n")
    );
  } catch (e) { return errorResult(e.message); }
});

// ════════════════════════════════════════════════
//  3. golden_get_book
// ════════════════════════════════════════════════
server.registerTool("golden_get_book", {
  title: "بيانات كتاب من الشاملة الذهبية",
  description: "يجلب بطاقة التعريف الكاملة بكتاب معين وسيرة مؤلفه باستخدام رقمه التعريفي.",
  inputSchema: z.object({ book_id: z.number().int() }),
}, async ({ book_id }) => {
  try {
    const book = await runQuery("GetBook", { book_id });
    if (!book) return errorResult(`لم يُعثر على الكتاب رقم ${book_id}`);
    
    return textResult(
      `## ${book.book_name}\n\n` +
      `- **المعرّف (Book ID):** ${book.book_id}\n` +
      `- **المؤلف:** ${book.author_name ?? "غير معروف"}\n` +
      `- **التصنيف:** ${book.category_name ?? "-"}\n\n` +
      `### بطاقة الكتاب:\n${book.betaka ?? "لا توجد بطاقة"}\n\n` +
      `### عن المؤلف:\n${book.author_info ?? "لا توجد معلومات عن المؤلف"}`
    );
  } catch (e) { return errorResult(e.message); }
});

// ════════════════════════════════════════════════
//  4. golden_get_page
// ════════════════════════════════════════════════
server.registerTool("golden_get_page", {
  title: "قراءة صفحة من الشاملة الذهبية",
  description: "يقرأ نص صفحة محددة من كتاب معين في الشاملة الذهبية باستخدام معرف الكتاب ورقم السجل.",
  inputSchema: z.object({
    book_id: z.number().int(),
    page_id: z.number().int().describe("رقم السجل (id) للصفحة"),
  }),
}, async ({ book_id, page_id }) => {
  try {
    const page = await runQuery("GetPage", { book_id, page_id });
    if (!page) return errorResult(`تعذر تحميل الصفحة ${page_id} للكتاب ${book_id}`);

    return textResult(
      `## صفحة ${page.page_number} (الجزء ${page.volume}) - كتاب ${book_id}\n` +
      `*(السجل الرقمي للمعرف: ${page.page_id})*\n\n` +
      `${page.content}`
    );
  } catch (e) { return errorResult(e.message); }
});

// ════════════════════════════════════════════════
//  5. golden_get_toc
// ════════════════════════════════════════════════
server.registerTool("golden_get_toc", {
  title: "فهرس محتويات كتاب في الذهبية",
  description: "يعرض فهرس العناوين التفصيلي لكتاب من الشاملة الذهبية.",
  inputSchema: z.object({
    book_id: z.number().int(),
    limit: z.number().int().min(1).max(500).default(100),
  }),
}, async ({ book_id, limit = 100 }) => {
  try {
    const titles = await runQuery("GetTOC", { book_id, limit });
    if (!titles || !titles.length) return textResult(`الكتاب ${book_id} لا يحتوي على عناوين مفهرسة.`);

    return textResult(
      `## فهرس محتويات الكتاب رقم ${book_id} (${titles.length} عنوان)\n\n` +
      titles.map(t => {
        const indent = "  ".repeat(Math.max(0, (t.level ?? 1) - 1));
        return `${indent}- **${t.title}** *(سجل الصفحة: ${t.page_id})*`;
      }).join("\n")
    );
  } catch (e) { return errorResult(e.message); }
});

// ════════════════════════════════════════════════
//  6. golden_search_pages
// ════════════════════════════════════════════════
server.registerTool("golden_search_pages", {
  title: "البحث النصي داخل كتاب محدد في الذهبية",
  description: "يبحث عن نص محدد في محتوى صفحات كتاب معين في الشاملة الذهبية ويرجع مقتطفات منها.",
  inputSchema: z.object({
    book_id: z.number().int().describe("رقم معرّف الكتاب"),
    query: z.string().describe("النص المراد البحث عنه"),
    limit: z.number().int().min(1).max(50).default(15),
  }),
}, async ({ book_id, query, limit = 15 }) => {
  try {
    const pages = await runQuery("SearchPages", { book_id, query, limit });
    if (!pages || !pages.length) return textResult(`لم يُعثر على أي تطابق للبحث عن "${query}" في هذا الكتاب.`);

    return textResult(
      `## نتائج البحث عن "${query}" في الكتاب رقم ${book_id} (${pages.length} تطابق)\n\n` +
      pages.map(p =>
        `### الجزء ${p.volume} - صفحة ${p.page_number} *(سجل الصفحة: ${p.page_id})*\n` +
        `> ${p.content.length > 500 ? p.content.substring(0, 500) + "... [مقتطع]" : p.content}`
      ).join("\n\n")
    );
  } catch (e) { return errorResult(e.message); }
});

// ─────────────────────────────────────────────
// تشغيل الخادم
// ─────────────────────────────────────────────
const transport = new StdioServerTransport();
await server.connect(transport);
process.stderr.write("[golden-shamela-mcp] ✅ الخادم جاهز للعمل متصلاً عبر stdio\n");
