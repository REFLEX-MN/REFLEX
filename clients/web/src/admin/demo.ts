import type { Campaign, Category, OrderStatus } from "@reflex/contracts";
import { price } from "../pricing";
import { RequestError } from "../requestError";
import type { Catalog } from "../types";
import { nextStep, type AdminApi, type AdminOrder, type AdminProduct, type Sale } from "./api";

type Data = {orders:AdminOrder[]; products:AdminProduct[]; categories:Category[]; campaigns:Campaign[]; sales:Sale[]};
const stamp = (minutes = 0) => new Date(Date.now() - minutes * 60000).toISOString();

function seed(catalog:Catalog):Data {
  const products = structuredClone(catalog.products);
  const states:OrderStatus[] = ["confirmed","pending","processing","shipped","confirmed","delivered","cancelled","delivered"];
  const orders = products.map((p,index):AdminOrder => {
    const delivery = index % 3 !== 1;
    const createdAt = stamp([4,17,35,51,94,130,200,520][index]);
    const deliveryFee = delivery ? 6000 : 0;
    const phone = "0000100"+index;
    const items = [p,...(index === 0 ? [products[7]] : [])].map(item => ({
      productId:item.id, productName:item.name, productImageUrl:item.images[0].url,
      size:item.sizes[2] ?? item.sizes[0], color:item.colors[0], quantity:1,
      unitPrice:price(item), preorder:index === 4,
    }));
    const subtotal = items.reduce((sum,item) => sum + item.unitPrice,0);
    return {
      id:"RF-"+(1048-index),userId:"sample-"+index,phone,createdAt,updatedAt:createdAt,
      items,status:states[index],deliveryOption:delivery ? "delivery" : "pickup",
      deliveryAddress:delivery ? {id:"demo",city:"Улаанбаатар",district:"Хан-Уул",khoroo:"15-р хороо",
        building:"12-р байр",apartment:"24",isDefault:true} : null,
      subtotal,deliveryFee,total:subtotal+deliveryFee,discount:0,appliedCoupons:[],
      paymentMethod:"qpay",paymentStatus:index === 6 ? "expired" : "paid",
    };
  });
  return {orders,products,categories:catalog.categories,campaigns:[],sales:[]};
}

// Fictional, per-viewer fixtures. Never read a shopper's stored account or call the real API.
export function demoAdmin(id:string, current:()=>string|null, catalog:Catalog):AdminApi {
  const role = id === "demo-00000001" ? "admin" : id === "demo-00000002" ? "staff" : "customer";
  const key = "reflex.admin.demo.v1."+id;
  function check(adminOnly = false) {
    if (current() !== id || role === "customer" || (adminOnly && role !== "admin")) throw new RequestError("forbidden");
  }
  function read():Data {
    check();
    const saved = localStorage.getItem(key);
    if (saved) return {campaigns:[],...JSON.parse(saved)};
    const initial = seed(catalog);
    localStorage.setItem(key,JSON.stringify(initial));
    return initial;
  }
  function write<T>(update:(data:Data)=>T) {
    const data = read();
    const result = update(data);
    localStorage.setItem(key,JSON.stringify(data));
    return result;
  }
  function upsert<T extends Category|AdminProduct|Campaign>(list:T[], itemId:string|undefined, data:Omit<T,"id"|"createdAt"|"updatedAt">) {
    const index = list.findIndex(item => item.id === itemId);
    const item = {...data,id:itemId ?? crypto.randomUUID(),createdAt:list[index]?.createdAt ?? stamp(),updatedAt:stamp()} as T;
    if (index < 0) list.unshift(item);
    else list[index] = item;
    return item;
  }
  return {
    async session() {
      check();
      return {profile:{id,phone:id.slice(5),addresses:[],role,createdAt:stamp(),updatedAt:stamp()},canRecordSales:role==="admin"};
    },
    orders:async () => read().orders,
    status:async (before,status) => write(({orders}) => {
      const order = orders.find(o => o.id === before.id)!;
      if (order.status!==before.status || order.paymentStatus!==before.paymentStatus) throw new RequestError("order_changed");
      if (["cancelled","delivered"].includes(order.status) || (status !== "cancelled" && nextStep(order)?.status !== status)) {
        throw new RequestError("order_status_terminal");
      }
      return Object.assign(order,{status,updatedAt:stamp()});
    }),
    products:async () => read().products,
    campaigns:async () => read().campaigns.sort((a,b)=>a.sortOrder-b.sortOrder),
    saveCampaign:async (id,data) => write(({campaigns})=>upsert<Campaign>(campaigns,id,data)),
    categories:async () => read().categories.sort((a,b)=>a.sortOrder-b.sortOrder),
    saveProduct:async (itemId,{expectedStock:_, ...data}) => write(({products}) => upsert<AdminProduct>(products,itemId,data)),
    saveCategory:async (itemId,data) => write(({categories}) => upsert<Category>(categories,itemId,data)),
    async sales() { check(true); return read().sales; },
    async sell(data,saleId) {
      check(true);
      return write(({products,sales}) => {
        const previous = sales.find(s => s.id === saleId);
        if (previous) return previous;
        const items = data.items.map(item => {
          const product = products.find(p=>p.id===item.productId)!;
          if (!(product.stock[item.size] >= item.quantity)) throw new RequestError("product_out_of_stock");
          product.stock[item.size] -= item.quantity;
          return {...item,productName:product.name,productImageUrl:product.images[0]?.url};
        });
        const total = items.reduce((sum,i) => sum + i.unitPrice*i.quantity,0);
        const sale = {...data,id:saleId,items,total,soldByUid:id,soldByName:"Демо",createdAt:stamp(),updatedAt:stamp()};
        sales.unshift(sale);
        return sale;
      });
    },
    async voidSale(saleId) {
      check(true);
      return write(({products,sales}) => {
        const sale = sales.find(s => s.id === saleId)!;
        if (sale.voidedAt) throw new RequestError("manual_sale_already_voided");
        for (const i of sale.items) products.find(p=>p.id===i.productId)!.stock[i.size] += i.quantity;
        sale.voidedAt = stamp();
        return sale;
      });
    },
    async dashboard() {
      check(true);
      const {products,orders} = read();
      const paid = orders.filter(o => o.paymentStatus === "paid" && o.status !== "cancelled");
      const lines = paid.flatMap(o=>o.items);
      const active = products.filter(p=>p.status==="active");
      const stock = active.map(p=>({productId:p.id,name:p.name,totalStock:Object.values(p.stock).reduce((a,b)=>a+b,0),
        outOfStockSizes:p.sizes.filter(s=>!p.stock[s])}));
      const topProducts = products.map(p=>{
        const items = lines.filter(i=>i.productId===p.id);
        return {productId:p.id,name:p.name,imageUrl:p.images[0]?.url,quantitySold:items.length,
          revenue:items.reduce((sum,i)=>sum+i.unitPrice*i.quantity,0)};
      }).filter(p=>p.quantitySold).sort((a,b)=>b.quantitySold-a.quantitySold);
      return {
        activeProducts:active.length,draftProducts:products.filter(p=>p.status==="draft").length,
        archivedProducts:products.filter(p=>p.status==="archived").length,
        productInsights:{windowDays:30,paidOrders:paid.length,unitsSold:lines.length,
          revenue:paid.reduce((sum,o)=>sum+o.total,0),topProducts,lowStock:stock.filter(p=>p.totalStock>0 && p.totalStock<=3),
          outOfStock:stock.filter(p=>!p.totalStock),staleProducts:[],staleProductCount:0,bestRated:[],worstRated:[]},
      };
    },
  };
}
