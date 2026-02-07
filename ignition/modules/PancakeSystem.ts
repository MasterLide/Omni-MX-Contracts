import { buildModule } from "@nomicfoundation/hardhat-ignition/modules";

export default buildModule("PancakeModule", (m) => {
  const pancakeFactory = m.contract("PancakeFactory",[m.getAccount(0)]);
  const wbnb = m.contract("WBNB");
  const pancakeRouter = m.contract("PancakeRouter",[pancakeFactory,wbnb]);

//  const init_code = m.call(pancakeFactory, "INIT_CODE_PAIR_HASH");

  return { pancakeFactory, wbnb, pancakeRouter };
});