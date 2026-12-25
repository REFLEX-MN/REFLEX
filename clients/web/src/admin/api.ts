import {
  SignedUploadResponseSchema, AdminDashboardSchema, AdminSessionResponseSchema, CategorySchema, ManualSaleSchema,
  ManualSaleMutationSchema, OrderSchema, OrderItemSchema, ProductMutationSchema, ProductSchema,
  CampaignSchema, CampaignMutationSchema, type Campaign, type Category, type OrderStatus,
} from "@reflex/contracts";
import { z } from "zod";
import { RequestError } from "../requestError";

const eta = z.object({etaMinDays:z.number().int().positive(), etaMaxDays:z.number().int().positive()})
  .refine(days => days.etaMaxDays >= days.etaMinDays).nullish();
const product = ProductSchema.extend({preorder:eta, isSupplierManaged:z.boolean().optional()});
export const productInput = ProductMutationSchema.omit({id:true}).extend({
  preorder:eta, expectedUpdatedAt:z.string().datetime().optional(), expectedStock:z.record(z.number().int().nonnegative()).optional(),
});
const order = OrderSchema.extend({
  items:OrderItemSchema.extend({preorder:z.boolean().default(false)}).array(),
});
const dashboard = AdminDashboardSchema.pick({
  activeProducts:true, draftProducts:true, archivedProducts:true, productInsights:true,
});
export type AdminProduct = z.infer<typeof product>;
export type ProductInput = z.infer<typeof productInput>;
export type AdminOrder = z.infer<typeof order>;
type Edit<T> = Omit<T,"id"|"createdAt"|"updatedAt"> & {expectedUpdatedAt?:string};
export type CampaignInput = Edit<Campaign>;
export type OrderSnapshot = Pick<AdminOrder,"id"|"status"|"paymentStatus">;
export const orderLimit = 200;
export type SaleInput = z.infer<typeof ManualSaleMutationSchema>;
export type Sale = z.infer<typeof ManualSaleSchema>;
export type Summary = z.infer<typeof dashboard>;
export type Session = z.infer<typeof AdminSessionResponseSchema>;
export interface AdminApi {
  session(): Promise<Session>;
  upload?(file:File, folder?:"products"|"campaigns"):Promise<{publicUrl:string;thumbnailUrl?:string|null}>;
  orders(): Promise<AdminOrder[]>;
  status(order:OrderSnapshot, status:OrderStatus, key:string): Promise<AdminOrder>;
  products(): Promise<AdminProduct[]>;
  saveProduct(id:string|undefined, data:ProductInput, key:string): Promise<AdminProduct>;
  campaigns():Promise<Campaign[]>;
  saveCampaign(id:string|undefined, data:CampaignInput, key:string):Promise<Campaign>;
  categories(): Promise<Category[]>;
  saveCategory(id:string|undefined, data:Edit<Category>, key:string): Promise<Category>;
  sales(): Promise<Sale[]>;
  sell(data:SaleInput, key:string): Promise<Sale>;
  voidSale(id:string, key:string): Promise<Sale>;
  dashboard(): Promise<Summary>;
}

type Request = <T extends z.ZodTypeAny>(path:string, schema:T, method?:string, data?:unknown, key?:string) => Promise<z.output<T>>;
export function connectedAdmin(request:Request, refreshRole:()=>Promise<unknown>):AdminApi {
  const path = (collection:string, id?:string) => collection + (id ? "/" + encodeURIComponent(id) : "");
  return {
    async session() {
      const role = await refreshRole();
      if (role !== "admin" && role !== "staff") {
        await request("bootstrap-allowlisted",z.object({ok:z.literal(true)}),"POST");
        await refreshRole();
      }
      return request("session",AdminSessionResponseSchema);
    },
    async upload(file,folder="products") {
      const target = await request("media/upload-url",SignedUploadResponseSchema,"POST",{
        fileName:file.name,contentType:file.type,folder,
      });
      // Only use the upload parameters. Auth headers stay on the configured API origin.
      await request("media/upload"+new URL(target.uploadUrl).search,z.object({ok:z.literal(true)}),"PUT",file);
      return {publicUrl:target.publicUrl,thumbnailUrl:target.thumbnailUrl};
    },
    orders:() => request("orders?limit="+orderLimit,order.array()),
    status:({id,status:before,paymentStatus},status,key) => request(path("orders",id)+"/status",order,"PATCH",
      {status,expected:{status:before,paymentStatus}},key),
    products:() => request("products",product.array()),
    saveProduct:(id,data,key) => request(path("products",id),product,id?"PUT":"POST",productInput.parse(data),key),
    campaigns:() => request("campaigns",CampaignSchema.array()),
    saveCampaign:(id,data,key) => request(path("campaigns",id),CampaignSchema,id?"PUT":"POST",{...CampaignMutationSchema.parse(data),expectedUpdatedAt:data.expectedUpdatedAt},key),
    categories:() => request("categories",CategorySchema.array()),
    saveCategory:(id,data,key) => request(path("categories",id),CategorySchema,id?"PUT":"POST",data,key),
    sales:() => request("manual-sales",ManualSaleSchema.array()),
    sell:(data,key) => request("manual-sales",ManualSaleSchema,"POST",ManualSaleMutationSchema.parse(data),key),
    voidSale:(id,key) => request(path("manual-sales",id)+"/void",ManualSaleSchema,"POST",undefined,key),
    dashboard:() => request("dashboard",dashboard),
  };
}

export function errorText(error:unknown) {
  if (error instanceof RequestError) {
    switch (error.code) {
      case "sale_storage": return "Борлуулалтыг аюулгүй хадгалахын тулд хөтчийн хадгалах эрхийг нээнэ үү.";
      case "order_changed": return "Захиалга эсвэл төлбөр өөрчлөгдсөн байна. Мэдээллийг дахин шалгана уу.";
      case "editor_stale": return "Мэдээлэл өөрчлөгдсөн байна. Цонхыг хааж, шинэчлээд дахин нээнэ үү.";
      case "primary_image_conflict": return "Энэ үндсэн зургийг өөр бараанд ашигласан байна.";
      case "forbidden": return "Энэ үйлдлийг хийх эрхгүй байна.";
      case "order_dispatched": return "Хүргэлтэд гарсан барааг буцааж авсны дараа цуцална уу.";
      case "order_status_terminal": return "Захиалга аль хэдийн хаагдсан байна. Жагсаалтыг шинэчилнэ үү.";
      case "supplier_managed_product": return "Нийлүүлэгчийн үнэ, үлдэгдэл болон сонголтыг өөрчлөх боломжгүй.";
      case "ub_arrival_required": return "Эхлээд УБ-д хүлээн авснаа баталгаажуулна уу.";
      case "manual_sale_already_voided": return "Энэ борлуулалтыг аль хэдийн цуцалсан байна.";
    }
    return error.message;
  }
  return "Хүсэлт амжилтгүй боллоо. Мэдээллээ шалгаад дахин оролдоно уу.";
}

export function nextStep(o:AdminOrder): {status:OrderStatus; label:string} | undefined {
  if (o.paymentStatus === "refunded" || (o.paymentMethod.toLowerCase() === "qpay" && o.paymentStatus !== "paid")) return;
  switch (o.status) {
    case "pending": return {status:"confirmed",label:"Захиалга баталгаажуулах"};
    case "confirmed":
      if (o.items.some(i => i.preorder)) return {status:"processing",label:"УБ-д хүлээж авсан"};
      return ship(o);
    case "processing": return ship(o);
    case "shipped": return {status:"delivered",label:"Хүлээлгэн өгсөн"};
  }
}
function ship(o:AdminOrder) {
  return {status:"shipped" as const,label:o.deliveryOption === "pickup" ? "Авахад бэлэн" : "Хүргэлтэд гаргах"};
}
