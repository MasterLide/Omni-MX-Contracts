import { buildModule } from "@nomicfoundation/hardhat-ignition/modules";

const vtb = 1000000000000000000n;

export default buildModule("VirtualModule", (m) => {
  const counter = m.contract("VirtualToken",[vtb,m.getAccount(0)]);
//  m.encodeFunctionCall(counter,"mint")
//  const mybn = m.staticCall(counter, "balanceOf", ["0xf39fd6e51aad88f6f4ce6ab8827279cfffb92266"]);
//  console.log('banis = %d',mybn);

  return { counter };
});
