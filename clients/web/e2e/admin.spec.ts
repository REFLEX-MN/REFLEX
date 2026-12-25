import { test, expect, type Page } from "@playwright/test";

async function login(page:Page,phone="00000001") {
  await page.goto("/admin");
  await page.getByLabel("Утасны дугаар").fill(phone);
  await page.getByRole("button",{name:"Код авах",exact:true}).click();
  await page.getByLabel("Баталгаажуулах код").fill("123456");
  await page.getByRole("button",{name:"Нэвтрэх",exact:true}).click();
}

test("orders, preorder receipt and access isolation",async ({page})=>{
  await login(page);
  const detail = page.getByRole("complementary");
  await expect(detail).toContainText("RF-1048");
  await page.getByRole("searchbox").fill("RF-1044");
  await expect(detail).toContainText("Урьдчилсан захиалга");
  page.on("dialog",d=>d.accept());
  await detail.getByText("УБ-д хүлээж авсан").click();
  await expect(detail.getByText("Авахад бэлэн")).toBeVisible();
  await page.reload();
  await page.getByRole("button",{name:/RF-1044/}).click();
  await expect(detail).toContainText("Бэлтгэж байна");
  await page.getByRole("button",{name:"Гарах"}).click();
  await expect(page.getByLabel("Утасны дугаар")).toBeVisible();
  await login(page,"99112233");
  await expect(page.getByRole("alert")).toContainText("эрх олгоогүй");
  await expect(page.getByText(/RF-1044/)).toHaveCount(0);
});

test("staff queue, pickup and restricted routes on a phone",async ({page})=>{
  await page.setViewportSize({width:390,height:844});
  await login(page,"00000002");
  await expect(page.getByRole("button",{name:/RF-1048/})).toBeVisible();
  await expect(page.getByRole("link",{name:"Тайлан"})).toHaveCount(0);
  await expect(page.getByRole("link",{name:"Борлуулалт"})).toHaveCount(0);
  await page.goto("/admin/dashboard");
  await expect(page).toHaveURL(/\/admin$/);
  await page.getByRole("button",{name:/RF-1047/}).click();
  page.on("dialog",d=>d.accept());
  await page.getByText("Захиалга баталгаажуулах").click();
  await expect(page.getByRole("button",{name:"Авахад бэлэн"})).toBeVisible();
  await page.getByRole("button",{name:"Захиалгууд"}).click();
  await page.getByRole("link",{name:"Бараа",exact:true}).click();
  await page.getByRole("button",{name:/График жинс/}).click();
  await page.getByLabel("Үлдэгдэл 1").fill("8");
  await page.getByRole("button",{name:"Хадгалах"}).click();
  await expect(page.getByRole("button",{name:/График жинс/})).toContainText("18 ш");
  await expect.poll(()=>page.evaluate(()=>document.documentElement.scrollWidth)).toBe(390);
});

test("admin creates a category and draft, records and voids a sale, sees reports",async ({page})=>{
  await login(page);
  await page.getByRole("link",{name:"Ангилал"}).click();
  await page.getByText("Ангилал нэмэх").click();
  await page.getByLabel("Нэр",{exact:true}).fill("Шинэ ангилал");
  await page.getByText("Хадгалах").click();
  await expect(page.getByText("Шинэ ангилал")).toBeVisible();
  await page.getByRole("link",{name:"Бараа",exact:true}).click();
  await page.getByText("Бараа нэмэх").click();
  await page.getByLabel("Нэр",{exact:true}).fill("Загвар");
  await page.getByRole("combobox",{name:"Ангилал",exact:true}).selectOption({label:"Шинэ ангилал"});
  await page.getByLabel("Үнэ (₮)").fill("10000");
  await page.getByLabel("Хэмжээ 1").fill("S");
  await page.getByLabel("Үлдэгдэл 1").fill("4");
  await page.getByText("Хадгалах").click();
  await expect(page.getByRole("button",{name:/Загвар/})).toContainText("Ноорог");
  await page.getByRole("link",{name:"Борлуулалт"}).click();
  await page.getByText("Бүртгэх",{exact:true}).click();
  page.on("dialog",d=>d.accept());
  await page.getByRole("dialog").getByRole("button",{name:/Бүртгэх/}).click();
  await expect(page.getByRole("article")).toContainText("Урт пуховик");
  await page.getByText("Борлуулалт цуцлах").click();
  await expect(page.getByRole("article")).toContainText("Цуцалсан");
  await page.getByRole("link",{name:"Тайлан"}).click();
  await expect(page.getByText("Эрэлттэй бараа")).toBeVisible();
});

test("staff publishes and disables a storefront banner",async ({page})=>{
  await login(page,"00000002");
  await page.getByRole("link",{name:"Баннер"}).click();
  await page.getByRole("button",{name:"Нэмэх"}).click();
  await page.getByLabel("Гарчиг").fill("Өвлийн цуглуулга");
  await page.getByLabel("Зургийн холбоос").fill(new URL("/demo/6.webp",page.url()).href);
  await page.getByRole("combobox",{name:"Очих хуудас"}).selectOption({label:"Урт пуховик"});
  await page.getByRole("checkbox",{name:"Идэвхтэй"}).check();
  await page.getByRole("button",{name:"Хадгалах"}).click();
  const banner = page.getByRole("img",{name:"Өвлийн цуглуулга"});
  await expect(banner).toBeVisible();
  await page.reload();
  await page.getByRole("button",{name:/Өвлийн цуглуулга/}).click();
  await page.getByRole("checkbox",{name:"Идэвхтэй"}).uncheck();
  await page.getByRole("button",{name:"Хадгалах"}).click();
  await expect(banner).toHaveCount(0);
  await expect(page.getByText(/Идэвхгүй/)).toBeVisible();
});

test("a lost sale response survives reload and can only debit inventory once",async ({page})=>{
  await login(page);
  await page.getByRole("link",{name:"Борлуулалт"}).click();
  await page.getByText("Бүртгэх",{exact:true}).click();
  const unit = page.getByLabel("Нэгж үнэ");
  await unit.clear();
  await expect(unit).toHaveValue("");
  await expect(page.getByRole("dialog").getByRole("button",{name:/Бүртгэх/})).toBeDisabled();
  await unit.fill("12000");
  await page.evaluate(()=>{
    const original = Storage.prototype.setItem;
    Storage.prototype.setItem = function(key,value) {
      original.call(this,key,value);
      if (key.startsWith("reflex.admin.demo.") && JSON.parse(value).sales.length) {
        Storage.prototype.setItem = original;
        throw new Error("Connection lost after commit");
      }
    };
  });
  page.on("dialog",d=>d.accept());
  await page.getByRole("dialog").getByRole("button",{name:/Бүртгэх/}).click();
  const retry = page.getByRole("button",{name:/Дахин баталгаажуулах/});
  await expect(retry).toBeVisible();
  await page.reload();
  await expect(page.getByRole("button",{name:"Бүртгэх",exact:true})).toBeDisabled();
  await retry.click();
  await expect(retry).toHaveCount(0);
  await expect(page.getByRole("article")).toHaveCount(1);
  await page.getByRole("link",{name:"Бараа",exact:true}).click();
  await expect(page.getByRole("button",{name:/Урт пуховик/})).toContainText("11 ш");
});

test("a failed background refresh keeps the editor open and a revoked session clears it",async ({page})=>{
  await login(page);
  await page.getByRole("link",{name:"Бараа",exact:true}).click();
  await page.getByRole("button",{name:/Урт пуховик/}).click();
  const name = page.getByRole("textbox",{name:"Нэр",exact:true});
  await name.fill("Хадгалаагүй нэр");
  await page.evaluate(()=>{
    const get = Storage.prototype.getItem;
    Storage.prototype.getItem = function(key) {
      if (key.startsWith("reflex.admin.demo.")) throw new Error("temporary failure");
      return get.call(this,key);
    };
    // Trigger the same refresh as the header without dismissing the native dialog.
    document.querySelector<HTMLButtonElement>('button[aria-label="Шинэчлэх"]')!.click();
  });
  await expect(page.locator('main [role="alert"]').first()).toBeAttached({timeout:10000});
  await expect(name).toHaveValue("Хадгалаагүй нэр");
  await page.evaluate(()=>{
    localStorage.setItem("reflex.demo.v1","demo-00000003");
    window.dispatchEvent(new StorageEvent("storage",{key:"reflex.demo.v1"}));
  });
  await expect(page.getByRole("alert")).toContainText("эрх олгоогүй");
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await expect(page.getByText("Урт пуховик")).toHaveCount(0);
});

test("idle lock removes private information",async ({page})=>{
  await page.clock.install();
  await login(page);
  await expect(page.getByRole("button",{name:/RF-1048/})).toBeVisible();
  await page.clock.fastForward(16*60*1000);
  await expect(page.getByLabel("Утасны дугаар")).toBeVisible();
  await expect(page.getByText(/RF-1048/)).toHaveCount(0);
});
